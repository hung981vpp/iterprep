"""HTTP framing/error/limit fixtures run through pinned HTTPCore, with fake I/O only."""

import json
import logging
import ssl
import time
from dataclasses import replace

import httpcore
import pytest
from pydantic import SecretStr

from app.agents.provider import ProviderError
from app.agents.provider_transport import network, transport
from app.agents.provider_transport.network import Deadline, PinnedBackend, SystemResolver
from app.agents.provider_transport.transport import SecureTransport, decode_json

from .fixtures import budget, credentials, limits, policy, response, spec


class Stream(httpcore.NetworkStream):
    def __init__(self, data):
        self.data, self.sent, self.tls_names, self.read_delay = data, [], [], 0

    def read(self, max_bytes, timeout=None):
        if self.read_delay:
            time.sleep(self.read_delay)
        part, self.data = self.data[:max_bytes], self.data[max_bytes:]
        return part

    def write(self, data, timeout=None):
        self.sent.append(bytes(data))

    def start_tls(self, ssl_context, server_hostname=None, timeout=None):
        assert ssl_context.check_hostname and ssl_context.verify_mode == ssl.CERT_REQUIRED
        self.tls_names.append(server_hostname)
        return self

    def close(self):
        pass


class Backend(httpcore.NetworkBackend):
    def __init__(self, stream):
        self.stream, self.connections = stream, []

    def connect_tcp(self, **kwargs):
        self.connections.append(kwargs)
        return self.stream


def wire(value=None, status=200, headers=(), raw=None):
    body = raw if raw is not None else json.dumps(value or response()).encode()
    return (
        f"HTTP/1.1 {status} Fixture\r\nContent-Type: application/json\r\n".encode()
        + f"Content-Length: {len(body)}\r\n".encode()
        + b"".join(k + b": " + v + b"\r\n" for k, v in headers)
        + b"\r\n"
        + body
    )


def post(monkeypatch, data, *, s=None, p=None, c=None, b=None):
    s = s or spec()
    p = p or policy(s)
    backend = Backend(Stream(data))
    monkeypatch.setattr(transport, "PinnedBackend", lambda *a: backend)
    client = SecureTransport(p)
    return (
        client,
        backend,
        lambda: client.post(
            s,
            c or credentials(s),
            {
                "OPENAI_RESPONSES_V1": "responses",
                "OPENAI_CHAT_COMPLETIONS_V1": "chat/completions",
                "OPENAI_EMBEDDINGS_V1": "embeddings",
            }[s.adapter],
            {"synthetic": True},
            b or budget(),
        ),
    )


def test_plain_chat_is_bounded_and_does_not_return_reasoning_or_tools(monkeypatch):
    s = spec("OPENAI_CHAT_COMPLETIONS_V1")
    stream = Stream(
        wire(
            {
                "choices": [
                    {
                        "message": {
                            "role": "assistant",
                            "content": "SYNTHETIC answer",
                            "reasoning_content": "SYNTHETIC hidden",
                        }
                    }
                ]
            }
        )
    )
    backend = Backend(stream)
    monkeypatch.setattr(transport, "PinnedBackend", lambda *a: backend)
    reply = SecureTransport(policy()).chat(
        s,
        credentials(s),
        [{"role": "user", "content": "SYNTHETIC question"}],
        max_output_tokens=512,
    )
    assert reply == "SYNTHETIC answer"
    request = b"".join(stream.sent)
    assert b"POST /v1/chat/completions" in request
    body = json.loads(request.split(b"\r\n\r\n", 1)[1])
    assert (
        body["max_completion_tokens"] == 512 and body["stream"] is False and body["store"] is False
    )
    assert "tools" not in body and "response_format" not in body


@pytest.mark.parametrize("kind", ["secret", "reasoning_only", "tool_call"])
def test_plain_chat_rejects_secret_reflections_and_non_answers(monkeypatch, kind):
    s = spec("OPENAI_CHAT_COMPLETIONS_V1")
    c = credentials(s)
    message = {"role": "assistant", "content": "SYNTHETIC answer"}
    if kind == "secret":
        message["content"] = c.bearer.get_secret_value()
    if kind == "reasoning_only":
        message = {"role": "assistant", "content": None, "reasoning_content": "SYNTHETIC hidden"}
    if kind == "tool_call":
        message["tool_calls"] = [{"type": "function", "function": {"name": "unsafe"}}]
    backend = Backend(Stream(wire({"choices": [{"message": message}]})))
    monkeypatch.setattr(transport, "PinnedBackend", lambda *a: backend)
    with pytest.raises(ProviderError, match="provider_invalid_structure"):
        SecureTransport(policy()).chat(s, c, [{"role": "user", "content": "SYNTHETIC"}])


def test_model_catalog_is_one_bounded_get_with_only_names_and_no_secret_logs(monkeypatch, caplog):
    data = {
        "data": [
            {"id": "cx/gpt-5.6-luna(max)", "owner": "SYNTHETIC_PRIVATE_METADATA"},
            {"id": "SYNTHETIC-model"},
            {"id": "cx/gpt-5.6-luna(max)"},
            {"id": "SYNTHETIC-canary-token"},
            {"id": "invalid model"},
            {"id": "model\n"},
            {"id": 42},
            {},
        ],
        "untrusted_metadata": "SYNTHETIC_MUST_DROP",
    }
    client, backend, _ = post(monkeypatch, wire(data))
    with caplog.at_level(logging.DEBUG):
        result = client.models("https://provider.example/v1", SecretStr("SYNTHETIC-canary-token"))
    assert result == ["cx/gpt-5.6-luna(max)", "SYNTHETIC-model"]
    outgoing = b"".join(backend.stream.sent)
    assert outgoing.startswith(b"GET /v1/models HTTP/1.1\r\n")
    assert b"Authorization: Bearer SYNTHETIC-canary-token\r\n" in outgoing
    assert outgoing.endswith(b"\r\n\r\n") and len(backend.connections) == 1
    assert backend.stream.tls_names == ["provider.example"]
    assert "SYNTHETIC-canary-token" not in caplog.text
    assert "SYNTHETIC_PRIVATE_METADATA" not in json.dumps(result)


@pytest.mark.parametrize(
    ("status", "value", "code"),
    [
        (401, {"error": {"message": "SYNTHETIC_PRIVATE"}}, "provider_auth"),
        (302, {}, "provider_redirect"),
        (404, {}, "provider_unsupported_capability"),
        (200, {"data": "not a list"}, "provider_invalid_structure"),
        (200, {"data": [{}] * 2001}, "provider_invalid_structure"),
    ],
)
def test_model_catalog_errors_do_not_retry_or_return_provider_body(
    monkeypatch, status, value, code
):
    client, backend, _ = post(monkeypatch, wire(value, status=status))
    with pytest.raises(ProviderError, match=code) as e:
        client.models("https://provider.example/v1", SecretStr("SYNTHETIC-canary-token"))
    assert len(backend.connections) == 1
    assert "SYNTHETIC_PRIVATE" not in str(e.value)


def test_model_catalog_destination_is_checked_before_network(monkeypatch):
    client, backend, _ = post(monkeypatch, wire({"data": []}))
    with pytest.raises(ProviderError, match="provider_policy_mismatch"):
        client.models("https://elsewhere.example/v1", SecretStr("SYNTHETIC-only"))
    assert not backend.connections


def test_model_catalog_can_return_confirmed_empty_list(monkeypatch):
    client, _, _ = post(monkeypatch, wire({"data": []}))
    assert client.models("https://provider.example/v1", SecretStr("SYNTHETIC-only")) == []


def test_no_proxy_cookie_redirect_or_header_environment_and_safe_logs(monkeypatch, caplog):
    for key in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "OPENAI_BASE_URL"):
        monkeypatch.setenv(key, "http://127.0.0.1:1/SYNTHETIC-trap")
    monkeypatch.setenv("SSL_CERT_FILE", "SYNTHETIC-missing-file")
    client, backend, call = post(monkeypatch, wire(headers=[(b"Set-Cookie", b"SYNTHETIC=cookie")]))
    with caplog.at_level(logging.DEBUG):
        assert call() == response()
    outgoing = b"".join(backend.stream.sent)
    assert outgoing.startswith(b"POST /v1/responses HTTP/1.1")
    assert b"Host: provider.example" in outgoing and b"Accept-Encoding: identity" in outgoing
    assert b"Cookie:" not in outgoing and b"SYNTHETIC-trap" not in outgoing
    assert backend.stream.tls_names == ["provider.example"] and len(backend.connections) == 1
    assert "SYNTHETIC-canary-token" not in caplog.text


@pytest.mark.parametrize(
    "status,code,upstream",
    [
        (301, "provider_redirect", {}),
        (307, "provider_redirect", {}),
        (401, "provider_auth", {}),
        (403, "provider_auth", {}),
        (429, "provider_rate_limit", {}),
        (500, "provider_server", {}),
        (404, "provider_unsupported_capability", {}),
        (400, "provider_unsupported_capability", {"error": {"code": "unsupported_parameter"}}),
        (429, "provider_quota", {"error": {"code": "insufficient_quota"}}),
    ],
)
def test_safe_error_no_hidden_retry_or_follow(monkeypatch, status, code, upstream):
    _, backend, call = post(
        monkeypatch,
        wire(upstream, status=status, headers=[(b"Location", b"https://attacker.example/key")]),
    )
    with pytest.raises(ProviderError, match=code) as error:
        call()
    assert len(backend.connections) == 1
    assert "attacker" not in str(error.value) and "SYNTHETIC-canary-token" not in str(error.value)


@pytest.mark.parametrize(
    "headers,raw,code",
    [
        ([(b"Content-Encoding", b"gzip")], None, "provider_compressed_response"),
        ([], b'{"bad": NaN}', "provider_invalid_structure"),
        ([], b'{"a":1,"a":2}', "provider_invalid_structure"),
        ([], b"not json", "provider_invalid_structure"),
        ([], b"\xff", "provider_invalid_structure"),
    ],
)
def test_malformed_or_compressed_response(monkeypatch, headers, raw, code):
    _, _, call = post(monkeypatch, wire(headers=headers, raw=raw))
    with pytest.raises(ProviderError, match=code):
        call()


def test_size_depth_deadline_and_concurrency_limits(monkeypatch):
    _, _, call = post(monkeypatch, wire(raw=b" " * 2000), p=policy(max_response_bytes=1000))
    with pytest.raises(ProviderError, match="provider_response_too_large"):
        call()
    _, _, call = post(
        monkeypatch, wire(headers=[(b"X-Filler", b"a" * 400)]), p=policy(max_header_bytes=256)
    )
    with pytest.raises(ProviderError, match="provider_headers_too_large"):
        call()
    _, _, call = post(monkeypatch, wire(), p=policy(max_request_bytes=2))
    with pytest.raises(ProviderError, match="provider_request_too_large"):
        call()
    client, _, call = post(monkeypatch, wire(), p=policy(max_concurrency=1))
    assert client.slots.acquire(False)
    with pytest.raises(ProviderError, match="provider_busy"):
        call()
    client.slots.release()
    assert call() == response()
    with pytest.raises(ProviderError):
        decode_json(b"[" * 33 + b"0" + b"]" * 33, limits())
    with pytest.raises(ProviderError):
        decode_json(b"[1,2,3,4]", limits(max_json_items=3))


def test_timeout_and_connection_exception_are_sanitized_without_retry(monkeypatch):
    _, backend, call = post(monkeypatch, wire())

    def fail(**kwargs):
        raise httpcore.ConnectTimeout("SYNTHETIC secret upstream")

    backend.connect_tcp = fail
    with pytest.raises(ProviderError, match="provider_timeout") as error:
        call()
    assert "secret" not in str(error.value)


def test_wrong_policy_key_or_destination_blocks_before_network(monkeypatch):
    s = spec()
    p = policy()
    p = p.model_copy(update={"ref": p.ref.model_copy(update={"version": 2})})
    _, backend, call = post(monkeypatch, wire(), p=p)
    with pytest.raises(ProviderError, match="provider_policy_mismatch"):
        call()
    assert not backend.connections
    _, backend, call = post(monkeypatch, wire(), c=replace(credentials(s), purpose="EMBEDDING"))
    with pytest.raises(ProviderError, match="credential_binding_mismatch"):
        call()
    assert not backend.connections
    client, backend, _ = post(monkeypatch, wire())
    with pytest.raises(ProviderError):
        client.post(s, credentials(s), "https://attacker.example", {}, budget())
    assert not backend.connections


def test_insecure_tls_context_is_never_accepted():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    with pytest.raises(ProviderError, match="provider_tls_policy"):
        SecureTransport(policy(), ssl_context=context)


class DNS:
    def __init__(self, values):
        self.values, self.calls = values, []

    def resolve(self, host, timeout):
        self.calls.append(host)
        return self.values


@pytest.mark.parametrize(
    "addresses", [("127.0.0.1",), ("169.254.169.254",), ("93.184.216.34", "10.0.0.1")]
)
def test_model_catalog_rejects_private_or_mixed_dns_before_sending_key(monkeypatch, addresses):
    dns = DNS(addresses)
    sockets = []
    monkeypatch.setattr(network.socket, "socket", lambda *a: sockets.append(a))
    client = SecureTransport(policy(), resolver=dns)
    with pytest.raises(ProviderError, match="provider_dns_rejected"):
        client.models("https://provider.example/v1", SecretStr("SYNTHETIC_KEY"))
    assert dns.calls == ["provider.example"] and not sockets


class Socket:
    def __init__(self, *a):
        self.connected = None
        self.closed = False

    def settimeout(self, *a):
        pass

    def setsockopt(self, *a):
        pass

    def connect(self, dest):
        self.connected = dest

    def getpeername(self):
        return self.connected

    def close(self):
        self.closed = True


def test_numeric_socket_binding_and_no_second_resolution(monkeypatch):
    sock = Socket()
    monkeypatch.setattr(network.socket, "socket", lambda *a: sock)
    dns = DNS(("93.184.216.34",))
    backend = PinnedBackend("provider.example", dns, Deadline(time.monotonic() + 1), limits())
    stream = backend.connect_tcp("provider.example", 443)
    assert sock.connected == ("93.184.216.34", 443) and dns.calls == ["provider.example"]
    with pytest.raises(ProviderError, match="provider_tls_required"):
        stream.write(b"secret")
    stream.close()


def test_actual_peer_mismatch_and_mixed_dns_are_blocked_before_write(monkeypatch):
    sock = Socket()
    sock.getpeername = lambda: ("127.0.0.1", 443)
    monkeypatch.setattr(network.socket, "socket", lambda *a: sock)
    backend = PinnedBackend(
        "provider.example", DNS(("93.184.216.34",)), Deadline(time.monotonic() + 1), limits()
    )
    with pytest.raises(ProviderError, match="provider_peer_mismatch"):
        backend.connect_tcp("provider.example", 443)
    assert sock.closed
    dns = DNS(("93.184.216.34", "127.0.0.1"))
    backend = PinnedBackend("provider.example", dns, Deadline(time.monotonic() + 1), limits())
    monkeypatch.setattr(network.socket, "socket", lambda *a: pytest.fail("No socket for mixed DNS"))
    with pytest.raises(ProviderError, match="provider_dns_rejected"):
        backend.connect_tcp("provider.example", 443)


def test_dns_timeout_holds_bounded_slot_until_real_lookup_finishes(monkeypatch):
    import threading

    entered = threading.Event()
    release = threading.Event()
    counter = []

    def lookup(*a, **k):
        counter.append(1)
        entered.set()
        release.wait(2)
        return [(None, None, None, None, ("93.184.216.34", 443))]

    monkeypatch.setattr(network.socket, "getaddrinfo", lookup)
    resolver = SystemResolver()
    try:
        for _ in range(4):
            with pytest.raises(ProviderError, match="provider_timeout"):
                resolver.resolve("provider.example", 0.01)
        assert entered.is_set() and len(counter) == 4
        with pytest.raises(ProviderError, match="provider_dns_busy"):
            resolver.resolve("provider.example", 0.01)
        assert len(counter) == 4
    finally:
        release.set()


def test_json_number_overflow_is_invalid_even_in_unused_metadata():
    with pytest.raises(ProviderError, match="provider_invalid_structure"):
        decode_json(b'{"unused":1e999}', limits())


def test_operator_denied_public_network_cannot_be_used(monkeypatch):
    backend = PinnedBackend(
        "provider.example",
        DNS(("93.184.216.34",)),
        Deadline(time.monotonic() + 1),
        limits(),
        ("93.184.216.0/24",),
    )
    monkeypatch.setattr(network.socket, "socket", lambda *a: pytest.fail("No socket for denied IP"))
    with pytest.raises(ProviderError, match="provider_dns_rejected"):
        backend.connect_tcp("provider.example", 443)


def test_numeric_wire_profile_is_bounded():
    with pytest.raises(ProviderError, match="provider_invalid_structure"):
        decode_json(b'{"number":0.' + b"0" * 100 + b"1}", limits())

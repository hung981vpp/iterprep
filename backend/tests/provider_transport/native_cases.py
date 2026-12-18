"""Real pinned HTTP/TLS in a no-egress Linux network namespace. Explicit CI runner only."""

import os
import socket
import ssl
import threading
import time
from concurrent.futures import ThreadPoolExecutor

import pytest

from app.agents.provider import ProviderError
from app.agents.provider_transport.adapters import ResponsesAdapter
from app.agents.provider_transport.transport import SecureTransport

from .fixtures import budget, credentials, plan, policy, spec
from .test_transport import DNS, wire
from .tls_fixture import TLSServer

pytestmark = pytest.mark.skipif(
    os.environ.get("ITERPREP_NATIVE_TRANSPORT") != "1", reason="isolated namespace runner required"
)
IP = "93.184.216.34"


def client(server, **caps):
    s = spec()
    resolver = DNS((IP,))
    transport = SecureTransport(
        policy(s, **caps), resolver=resolver, ssl_context=server.client_context
    )
    return s, resolver, transport


def test_real_pinned_http_tls_dns_rebinding_and_ambient_proxy_isolation(tmp_path, monkeypatch):
    with TLSServer(tmp_path, address=IP, port=443) as server:
        s, dns, t = client(server)
        for key in ("HTTPS_PROXY", "ALL_PROXY", "OPENAI_BASE_URL"):
            monkeypatch.setenv(key, "http://127.0.0.1:1/SYNTHETIC-trap")
        monkeypatch.setattr(
            socket, "getaddrinfo", lambda *a, **k: pytest.fail("No second DNS resolution")
        )
        adapter = ResponsesAdapter(s, credentials(s), t)
        assert adapter.generate({}, kind="PLAN", budget=budget()).value == plan()
        assert dns.calls == ["provider.example"] and server.sni == ["provider.example"]
        assert len(server.requests) == 1
        head, _ = server.requests[0]
        assert head.startswith(b"POST /v1/responses HTTP/1.1") and b"Host: provider.example" in head
        assert b"Authorization: Bearer SYNTHETIC-canary-token" in head
        assert b"Cookie:" not in head and b"x-openai-actor-authorization" not in head
        dns.values = ("127.0.0.1",)
        with pytest.raises(ProviderError, match="provider_dns_rejected"):
            adapter.generate({}, kind="PLAN", budget=budget())
        assert len(server.requests) == 1


def test_real_mixed_dns_is_blocked_without_tls_or_credentials(tmp_path):
    with TLSServer(tmp_path, address=IP, port=443) as server:
        s, dns, t = client(server)
        dns.values = (IP, "127.0.0.1")
        with pytest.raises(ProviderError, match="provider_dns_rejected"):
            t.post(s, credentials(s), "responses", {}, budget())
        assert not server.sni and not server.requests


@pytest.mark.parametrize("kind", ["wrong-host", "untrusted-ca", "expired"])
def test_real_transport_tls_failure_sends_no_credentials(tmp_path, kind):
    with TLSServer(
        tmp_path,
        address=IP,
        port=443,
        hostname="other.example" if kind == "wrong-host" else "provider.example",
        expired=kind == "expired",
    ) as server:
        s, dns, t = client(server)
        if kind == "untrusted-ca":
            t = SecureTransport(policy(s), resolver=dns, ssl_context=ssl.create_default_context())
        with pytest.raises(ProviderError, match="provider_tls"):
            t.post(s, credentials(s), "responses", {}, budget())
        assert not server.requests and len(dns.calls) == 1


def test_real_redirect_has_single_request_and_never_follows(tmp_path):
    def redirect(tls):
        tls.sendall(wire(status=307, headers=[(b"Location", b"https://attacker.example/key")]))

    with TLSServer(tmp_path, address=IP, port=443, handler=redirect) as server:
        s, dns, t = client(server)
        with pytest.raises(ProviderError, match="provider_redirect"):
            t.post(s, credentials(s), "responses", {}, budget())
        assert len(dns.calls) == 1 and len(server.requests) == 1


def test_real_slow_trickle_obeys_total_deadline(tmp_path):
    def trickle(tls):
        for byte in wire():
            tls.sendall(bytes([byte]))
            time.sleep(0.01)

    with TLSServer(tmp_path, address=IP, port=443, handler=trickle) as server:
        s, dns, t = client(server)
        start = time.monotonic()
        with pytest.raises(ProviderError, match="provider_timeout"):
            t.post(s, credentials(s), "responses", {}, budget(timeout_seconds=0.08))
        assert time.monotonic() - start < 0.5 and len(dns.calls) == 1


def test_real_header_and_body_bounds(tmp_path):
    def huge(tls):
        tls.sendall(wire(headers=[(b"X-SYNTHETIC", b"x" * 5000)]))

    with TLSServer(tmp_path, address=IP, port=443, handler=huge) as server:
        s, _, t = client(server, max_header_bytes=512)
        with pytest.raises(ProviderError, match="provider_headers_too_large"):
            t.post(s, credentials(s), "responses", {}, budget())

    def bigbody(tls):
        tls.sendall(wire(raw=b"x" * 5000))

    with TLSServer(tmp_path, address=IP, port=443, handler=bigbody) as server:
        s, _, t = client(server, max_response_bytes=1024)
        with pytest.raises(ProviderError, match="provider_response_too_large"):
            t.post(s, credentials(s), "responses", {}, budget())


def test_real_concurrency_slot_released_after_success(tmp_path):
    release = threading.Event()

    def blocked(tls):
        release.wait(1)
        tls.sendall(wire())

    with TLSServer(tmp_path, address=IP, port=443, handler=blocked) as server:
        s, _, t = client(server, max_concurrency=1, pool_seconds=0.03)

        def call():
            return t.post(s, credentials(s), "responses", {}, budget())

        with ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(call)
            try:
                assert server.entered.wait(1)
                with pytest.raises(ProviderError, match="provider_busy"):
                    call()
            finally:
                release.set()
            assert future.result(timeout=2)["status"] == "completed"
        assert call()["status"] == "completed" and len(server.requests) == 2


@pytest.mark.parametrize("raw", [b"BROKEN\r\n\r\n", b"HTTP/1.1 100 Continue\r\n\r\n"])
def test_real_malformed_or_unsolicited_informational_head(tmp_path, raw):
    def invalid(tls):
        tls.sendall(raw)

    with TLSServer(tmp_path, address=IP, port=443, handler=invalid) as server:
        s, _, t = client(server)
        with pytest.raises(ProviderError, match="provider_protocol"):
            t.post(s, credentials(s), "responses", {}, budget())


# A1 final-review additions. The original eleven namespace cases remain unchanged.
def test_real_keylog_env_is_ignored_with_verified_tls(tmp_path, monkeypatch):
    with TLSServer(tmp_path, address=IP, port=443) as server:
        path = tmp_path / "must-not-log.keys"
        monkeypatch.setenv("SSLKEYLOGFILE", str(path))
        before = dict(os.environ)
        s = spec()
        t = SecureTransport(policy(s), resolver=DNS((IP,)))
        for ca in server.client_context.get_ca_certs(binary_form=True):
            t.context.load_verify_locations(cadata=ssl.DER_cert_to_PEM_cert(ca))
        assert (
            ResponsesAdapter(s, credentials(s), t).generate({}, kind="PLAN", budget=budget()).value
            == plan()
        )
        assert t.context.keylog_filename is None and not path.exists()
        assert t.context.check_hostname and t.context.verify_mode == ssl.CERT_REQUIRED
        assert t.context.minimum_version >= ssl.TLSVersion.TLSv1_2
        assert dict(os.environ) == before
        assert server.sni == ["provider.example"] and len(server.requests) == 1


def test_real_late_key_logging_change_is_blocked_before_tls(tmp_path):
    with TLSServer(tmp_path, address=IP, port=443) as server:
        s, _, t = client(server)
        path = tmp_path / "caller.keys"
        original = []

        class MutatingDNS:
            def resolve(self, host, timeout):
                t.context.keylog_filename = str(path)
                original.append(path.read_bytes())
                return (IP,)

        t.resolver = MutatingDNS()
        with pytest.raises(ProviderError, match="provider_tls_policy"):
            t.post(s, credentials(s), "responses", {}, budget())
        assert path.read_bytes() == original[0]
        assert not server.sni and not server.requests


def test_real_debug_logging_and_safe_provider_request_id(tmp_path, caplog):
    import logging
    from uuid import UUID

    canary = "SYNTHETIC-canary-token"

    def reflected(tls):
        raw = wire(
            headers=[(b"X-Echo-Secret", canary.encode()), (b"X-Request-ID", b"req_native_safe-7")]
        )
        tls.sendall(raw.replace(b"200 Fixture", b"200 " + canary.encode()))

    with TLSServer(tmp_path, address=IP, port=443, handler=reflected) as server:
        s, _, t = client(server)
        with caplog.at_level(logging.DEBUG):
            result = ResponsesAdapter(s, credentials(s), t).generate(
                {}, kind="PLAN", budget=budget()
            )
        assert result.value == plan() and result.request_id == "req_native_safe-7"
        assert canary not in caplog.text and "req_native_safe-7" not in caplog.text
        assert all(canary not in repr(r.__dict__) for r in caplog.records)
        ours = [r for r in caplog.records if hasattr(r, "internal_correlation_id")]
        assert ours and all(UUID(r.internal_correlation_id) for r in ours)
        assert len(server.requests) == 1


def test_real_debug_malformed_header_cannot_leak_upstream_exception(tmp_path, caplog):
    import logging

    canary = "SYNTHETIC-canary-token"

    def malformed(tls):
        tls.sendall(b"HTTP/1.1 200 OK\r\n" + canary.encode() + b"\r\n\r\n")

    with TLSServer(tmp_path, address=IP, port=443, handler=malformed) as server:
        s, _, t = client(server)
        with caplog.at_level(logging.DEBUG):
            with pytest.raises(ProviderError, match="provider_protocol") as error:
                t.post(s, credentials(s), "responses", {}, budget())
        assert str(error.value) == "provider_protocol" and canary not in caplog.text
        assert all(canary not in repr(r.__dict__) for r in caplog.records)
        assert len(server.requests) == 1


@pytest.mark.parametrize(
    "values,expected",
    [
        ([4e38, 0, 0], None),
        ([1e-46, 1e-46, 1e-46], None),
        ([0.1, 0.2, 0.3], (0.10000000149011612, 0.20000000298023224, 0.30000001192092896)),
    ],
)
def test_real_embedding_float32_and_request_id(tmp_path, values, expected):
    from app.agents.provider_transport.adapters import OpenAIEmbeddingsAdapter

    def embedding(tls):
        tls.sendall(
            wire(
                {"data": [{"index": 0, "embedding": values}]},
                headers=[(b"X-Request-ID", b"req_embedding_native-3")],
            )
        )

    with TLSServer(tmp_path, address=IP, port=443, handler=embedding) as server:
        s = spec("OPENAI_EMBEDDINGS_V1")
        t = SecureTransport(policy(s), resolver=DNS((IP,)), ssl_context=server.client_context)
        adapter = OpenAIEmbeddingsAdapter(s, credentials(s), t)
        if expected is None:
            with pytest.raises(ProviderError, match="embedding_invalid_vector"):
                adapter.embed(("SYNTHETIC",), budget=budget())
        else:
            result = adapter.embed(("SYNTHETIC",), budget=budget())
            assert result.vectors == (expected,) and result.request_id == "req_embedding_native-3"
        assert len(server.requests) == 1


def test_real_http_error_keeps_only_safe_optional_provider_id(tmp_path, caplog):
    import logging

    canary = "SYNTHETIC-canary-token"

    def rejected(tls):
        tls.sendall(
            wire(
                {"error": {"message": canary}},
                status=429,
                headers=[(b"X-Request-ID", b"req_native_error-4")],
            )
        )

    with TLSServer(tmp_path, address=IP, port=443, handler=rejected) as server:
        s, _, t = client(server)
        with caplog.at_level(logging.DEBUG):
            with pytest.raises(ProviderError, match="provider_rate_limit") as error:
                t.post(s, credentials(s), "responses", {}, budget())
        assert error.value.request_id == "req_native_error-4" and error.value.retryable
        assert canary not in caplog.text and "req_native_error-4" not in caplog.text
        assert error.value.args == ("provider_rate_limit",) and len(server.requests) == 1


@pytest.mark.parametrize("purpose", ["GENERATION", "EMBEDDING"])
def test_real_private_provider_pin_tls_and_unexpected_dns(tmp_path, purpose):
    from app.agents.provider_transport.contracts import PrivateEndpoint, SecurityPolicy

    host = "synthetic-node.synthetic-tailnet.ts.net"
    url = "https://" + host + "/v1"
    with TLSServer(tmp_path, address="100.64.0.7", port=443, hostname=host) as server:
        adapter = "OPENAI_RESPONSES_V1" if purpose == "GENERATION" else "OPENAI_EMBEDDINGS_V1"
        path = "responses" if purpose == "GENERATION" else "embeddings"
        s = spec(adapter=adapter, base_url=url)
        p = policy(s)
        p = SecurityPolicy(
            **(
                p.model_dump()
                | {
                    "private_endpoints": (
                        PrivateEndpoint(
                            base_url=url, purpose=purpose, peer_addresses=("100.64.0.7",)
                        ),
                    )
                }
            )
        )
        dns = DNS(("100.64.0.7",))
        t = SecureTransport(p, resolver=dns, ssl_context=server.client_context)
        t.post(s, credentials(s), path, {"input": ["SYNTHETIC"]}, budget())
        assert server.sni == [host] and len(server.requests) == 1
        assert b"Host: " + host.encode() in server.requests[0][0]
        dns.values = ("100.64.0.7", "93.184.216.34")
        with pytest.raises(ProviderError, match="provider_dns_rejected"):
            t.post(s, credentials(s), path, {}, budget())
        assert len(server.requests) == 1

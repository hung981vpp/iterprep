"""A1-F01..04 security/contract regressions. Synthetic keys/certs, no live provider."""

import logging
import math
import os
import ssl
import struct
import threading
from concurrent.futures import ThreadPoolExecutor
from uuid import UUID

import certifi
import pytest

from app.agents.provider import ProviderError
from app.agents.provider_transport import transport
from app.agents.provider_transport.adapters import (
    ChatCompletionsAdapter,
    OpenAIEmbeddingsAdapter,
    ResponsesAdapter,
    XingchiResponsesAdapter,
)
from app.agents.provider_transport.diagnostics import CORE_LOGGERS
from app.agents.provider_transport.tls import client_context
from app.agents.provider_transport.transport import SecureTransport, _provider_request_id
from app.rag.pipeline import vector

from .fixtures import (
    RecordingTransport,
    budget,
    chat_response,
    credentials,
    plan,
    policy,
    response,
    spec,
)
from .test_tls import stream
from .test_transport import Backend, Stream, post, wire
from .tls_fixture import TLSServer

CANARY = "SYNTHETIC-canary-token"


def test_default_context_ignores_keylog_env_and_preserves_certifi_and_tls(tmp_path, monkeypatch):
    path = tmp_path / "must-not-exist.keys"
    with TLSServer(tmp_path) as server:
        monkeypatch.setenv("SSLKEYLOGFILE", str(path))
        before = dict(os.environ)
        t = SecureTransport(policy())
        context = t.context
        expected = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        expected.load_verify_locations(cafile=certifi.where())
        assert set(context.get_ca_certs(binary_form=True)) == set(
            expected.get_ca_certs(binary_form=True)
        )
        assert context.keylog_filename is None
        assert context.check_hostname and context.verify_mode == ssl.CERT_REQUIRED
        assert context.minimum_version >= ssl.TLSVersion.TLSv1_2
        assert context.verify_flags & ssl.VERIFY_X509_STRICT
        assert context.verify_flags & ssl.VERIFY_X509_PARTIAL_CHAIN
        # The only extra trust here is a synthetic CA injected by this isolated test.
        for ca in server.client_context.get_ca_certs(binary_form=True):
            context.load_verify_locations(cadata=ssl.DER_cert_to_PEM_cert(ca))
        connection = stream(server)
        try:
            connection.start_tls(context, server_hostname="provider.example")
        finally:
            connection.close()
        assert not path.exists()
        assert dict(os.environ) == before


def test_injected_key_logging_context_is_rejected_without_mutation(tmp_path):
    path = tmp_path / "caller-controlled.keys"
    context = client_context()
    context.keylog_filename = str(path)
    original = path.read_bytes()
    before = dict(os.environ)
    with pytest.raises(ProviderError, match="provider_tls_policy"):
        SecureTransport(policy(), ssl_context=context)
    assert path.read_bytes() == original
    assert context.keylog_filename == str(path)
    assert dict(os.environ) == before


def test_key_logging_enabled_after_construction_blocks_before_dns(tmp_path, monkeypatch):
    t, backend, call = post(monkeypatch, wire())
    path = tmp_path / "later-mutation.keys"
    t.context.keylog_filename = str(path)
    original = path.read_bytes()
    with pytest.raises(ProviderError, match="provider_tls_policy"):
        call()
    assert not backend.connections and path.read_bytes() == original


def test_stream_rechecks_key_logging_before_handshake(tmp_path):
    with TLSServer(tmp_path) as server:
        connection = stream(server)
        path = tmp_path / "injected.keys"
        server.client_context.keylog_filename = str(path)
        before = path.read_bytes()
        with pytest.raises(ProviderError, match="provider_tls_policy"):
            connection.start_tls(server.client_context, server_hostname="provider.example")
        assert path.read_bytes() == before
        assert not server.requests and not server.sni


def assert_no_canary_records(caplog):
    assert CANARY not in caplog.text
    assert all(CANARY not in repr(r.__dict__) for r in caplog.records)
    ours = [r for r in caplog.records if r.name == "app.agents.provider_transport"]
    assert ours
    assert all(UUID(r.internal_correlation_id) for r in ours)
    assert all(not r.exc_info and not r.stack_info for r in ours)


def test_reflected_headers_reason_and_metadata_never_reach_debug_logs(monkeypatch, caplog):
    raw = wire(
        headers=[
            (b"X-Echo-Secret", CANARY.encode()),
            (b"Set-Cookie", CANARY.encode()),
            (b"X-Request-ID", CANARY.encode()),
        ]
    ).replace(b"200 Fixture", b"200 " + CANARY.encode())
    _, backend, call = post(monkeypatch, raw)
    states = {name: logging.getLogger(name).level for name in CORE_LOGGERS}
    filters = {name: tuple(logging.getLogger(name).filters) for name in CORE_LOGGERS}
    with caplog.at_level(logging.DEBUG):
        result = call()
        logging.getLogger("httpcore.http11").debug("outside_A1_scope_control")
    assert result == response() and result.provider_request_id is None
    assert CANARY.encode() in b"".join(backend.stream.sent)
    assert "outside_A1_scope_control" in caplog.text
    assert_no_canary_records(caplog)
    assert {name: logging.getLogger(name).level for name in CORE_LOGGERS} == states
    assert {name: tuple(logging.getLogger(name).filters) for name in CORE_LOGGERS} == filters
    assert all(
        r.name != "httpcore.http11" or r.getMessage() == "outside_A1_scope_control"
        for r in caplog.records
    )


@pytest.mark.parametrize(
    "raw,code",
    [
        (b"HTTP/1.1 " + CANARY.encode() + b"\r\n\r\n", "provider_protocol"),
        (b"HTTP/1.1 200 OK\r\n" + CANARY.encode() + b"\r\n\r\n", "provider_protocol"),
        (wire({"error": {"code": "unknown", "message": CANARY}}, status=400), "provider_request"),
        (wire(raw=CANARY.encode()), "provider_invalid_structure"),
    ],
)
def test_malformed_protocol_and_exception_bodies_safe_under_debug(monkeypatch, caplog, raw, code):
    _, _, call = post(monkeypatch, raw)
    with caplog.at_level(logging.DEBUG):
        with pytest.raises(ProviderError, match=code) as error:
            call()
        logging.getLogger("httpcore.connection").debug("scope_reset_after_error")
    assert str(error.value) == code
    assert "scope_reset_after_error" in caplog.text
    assert_no_canary_records(caplog)
    failed = [r for r in caplog.records if r.getMessage() == "provider_transport_failed"]
    assert len(failed) == 1 and failed[0].error_code == code


def test_logging_scope_is_concurrent_and_never_changes_process_logger_levels(monkeypatch, caplog):
    entered = threading.Barrier(3)
    release = threading.Event()

    class Blocked(Stream):
        def read(self, *args, **kwargs):
            entered.wait(timeout=2)
            release.wait(timeout=2)
            return super().read(*args, **kwargs)

    def factory(*args):
        data = wire(headers=[(b"X-Reflected-Secret", CANARY.encode())])
        return Backend(Blocked(data))

    monkeypatch.setattr(transport, "PinnedBackend", factory)
    t = SecureTransport(policy())
    s = spec()
    levels = {name: logging.getLogger(name).level for name in CORE_LOGGERS}

    def call():
        return t.post(s, credentials(s), "responses", {}, budget())

    with caplog.at_level(logging.DEBUG), ThreadPoolExecutor(max_workers=2) as pool:
        futures = [pool.submit(call), pool.submit(call)]
        try:
            entered.wait(timeout=2)
            assert {name: logging.getLogger(name).level for name in CORE_LOGGERS} == levels
            logging.getLogger("httpcore.http11").debug("unrelated_thread_control")
        finally:
            release.set()
        assert all(f.result(timeout=2) == response() for f in futures)
    assert "unrelated_thread_control" in caplog.text
    assert_no_canary_records(caplog)
    ids = {
        r.internal_correlation_id for r in caplog.records if hasattr(r, "internal_correlation_id")
    }
    assert len(ids) == 2


@pytest.mark.parametrize(
    "values",
    [
        [4e38, 0, 0],
        [-4e38, 1, 0],
        [1e308, 1, 0],
        [1e-46, 1e-46, 1e-46],
        [0, 0, 0],
        [math.nan, 1, 0],
        [math.inf, 1, 0],
        [-math.inf, 1, 0],
    ],
)
def test_embedding_rejects_invalid_target_float32_representation(values):
    s = spec("OPENAI_EMBEDDINGS_V1")
    t = RecordingTransport({"data": [{"index": 0, "embedding": values}]}, s)
    with pytest.raises(ProviderError, match="embedding_invalid_vector"):
        OpenAIEmbeddingsAdapter(s, credentials(s), t).embed(("SYNTHETIC",), budget=budget())
    assert len(t.calls) == 1


@pytest.mark.parametrize(
    "values,expected",
    [
        ([0.1, 0.2, 0.3], (0.10000000149011612, 0.20000000298023224, 0.30000001192092896)),
        ([2**-149, 0, 0], (2**-149, 0.0, 0.0)),
        ([1e-46, 1, 0], (0.0, 1.0, 0.0)),
        ([math.ldexp(2 - 2**-23, 127), -1, 2], (math.ldexp(2 - 2**-23, 127), -1.0, 2.0)),
    ],
)
def test_embedding_returns_exact_float32_values_without_rescaling(values, expected):
    s = spec("OPENAI_EMBEDDINGS_V1")
    t = RecordingTransport({"data": [{"index": 0, "embedding": values}]}, s)
    result = OpenAIEmbeddingsAdapter(s, credentials(s), t).embed(("SYNTHETIC",), budget=budget())
    assert result.vectors == (expected,)
    assert all(struct.unpack("<f", struct.pack("<f", v))[0] == v for v in result.vectors[0])
    assert vector([4e38, 0, 0], 3) == [4e38, 0.0, 0.0]  # Legacy behavior is unchanged.
    assert vector([0.1, 0.2, 0.3], 3) == [0.1, 0.2, 0.3]


@pytest.mark.parametrize(
    "headers,expected",
    [
        ([], None),
        ([(b"X-Request-ID", b"req_synthetic-1.A:2")], "req_synthetic-1.A:2"),
        (
            [(b"request-id", b"12345678-1234-1234-1234-123456789012")],
            "12345678-1234-1234-1234-123456789012",
        ),
        ([(b"x-request-id", b"")], None),
        ([(b"x-request-id", b"a" * 129)], None),
        ([(b"x-request-id", b"with space")], None),
        ([(b"x-request-id", b"line\nfeed")], None),
        ([(b"x-request-id", b"\xff")], None),
        ([(b"x-request-id", b"same"), (b"X-REQUEST-ID", b"same")], None),
        ([(b"x-request-id", b"one"), (b"request-id", b"two")], None),
        ([(b"x-request-id", CANARY.encode())], None),
        ([(b"x-request-id", b"req_" + CANARY.encode())], None),
    ],
)
def test_safe_optional_request_id_contract(headers, expected):
    assert _provider_request_id(headers, credentials(spec())) == expected


@pytest.mark.parametrize("request_id", [None, "req_synthetic-ABC:1"])
@pytest.mark.parametrize("kind", ["responses", "chat", "xingchi", "embeddings"])
def test_every_adapter_preserves_provider_id_without_internal_id_fallback(kind, request_id):
    if kind == "embeddings":
        s = spec("OPENAI_EMBEDDINGS_V1")
        t = RecordingTransport({"data": [{"index": 0, "embedding": [1, 2, 3]}]}, s, request_id)
        result = OpenAIEmbeddingsAdapter(s, credentials(s), t).embed(
            ("SYNTHETIC",), budget=budget()
        )
    else:
        cls = ResponsesAdapter
        s = spec()
        output = response()
        c = credentials(s)
        if kind == "chat":
            cls = ChatCompletionsAdapter
            s = spec("OPENAI_CHAT_COMPLETIONS_V1")
            c = credentials(s)
            output = chat_response()
        elif kind == "xingchi":
            from pydantic import SecretStr

            cls = XingchiResponsesAdapter
            s = spec(
                base_url="https://api.xingchiapi.com/v1",
                model="gpt-6-luna",
                profile="XINGCHI_RESPONSES_V1",
                bearer_mode="PROHIBITED",
            )
            c = credentials(s, bearer=None, vendor=SecretStr("SYNTHETIC-vendor"))
        t = RecordingTransport(output, s, request_id)
        result = cls(s, c, t).generate({}, kind="PLAN", budget=budget())
        assert result.value == plan()
    assert result.request_id == request_id
    assert len(t.calls) == 1


@pytest.mark.parametrize(
    "headers,expected",
    [
        ([], None),
        ([(b"X-Request-ID", b"req_transport-7")], "req_transport-7"),
        ([(b"X-Request-ID", b"not a valid id")], None),
        ([(b"X-Request-ID", CANARY.encode())], None),
    ],
)
def test_transport_propagates_only_validated_id_never_raw_headers(
    monkeypatch, caplog, headers, expected
):
    body = response()
    body["id"] = "resp_not_a_request_id"
    client, _, call = post(monkeypatch, wire(body, headers=headers))
    with caplog.at_level(logging.DEBUG):
        envelope = call()
    assert envelope.provider_request_id == expected
    assert not hasattr(envelope, "headers")
    assert "resp_not_a_request_id" not in repr(envelope)
    ours = [r for r in caplog.records if hasattr(r, "internal_correlation_id")]
    assert ours and all(r.internal_correlation_id != expected for r in ours)
    s = spec()
    # Fresh fake stream: a second real HTTP attempt is never inferred from prior metadata.
    fresh, _, _ = post(monkeypatch, wire(body, headers=headers))
    assert (
        ResponsesAdapter(s, credentials(s), fresh)
        .generate({}, kind="PLAN", budget=budget())
        .request_id
        == expected
    )


def test_pinned_httpcore_source_loggers_match_the_guarded_audit():
    import inspect
    import re
    from importlib.metadata import version
    from pathlib import Path

    import httpcore

    assert version("httpcore") == "1.0.9"
    source = Path(inspect.getfile(httpcore)).parent / "_sync"
    observed = set()
    for file in source.glob("*.py"):
        observed.update(
            re.findall(r'logging\.getLogger\("([^"]+)"', file.read_text(encoding="utf-8"))
        )
    assert observed == set(CORE_LOGGERS)


@pytest.mark.parametrize(
    "status,raw,code,retryable",
    [
        (401, None, "provider_auth", False),
        (429, None, "provider_rate_limit", True),
        (500, None, "provider_server", True),
        (200, b"not JSON", "provider_invalid_structure", False),
    ],
)
def test_safe_request_id_survives_http_and_parse_failure(
    monkeypatch, caplog, status, raw, code, retryable
):
    data = wire(
        {"error": {"message": CANARY}},
        status=status,
        raw=raw,
        headers=[(b"X-Request-ID", b"req_error_safe-9")],
    )
    _, _, call = post(monkeypatch, data)
    with caplog.at_level(logging.DEBUG):
        with pytest.raises(ProviderError, match=code) as error:
            call()
    assert error.value.request_id == "req_error_safe-9"
    assert error.value.retryable is retryable and error.value.args == (code,)
    assert not hasattr(error.value, "headers")
    assert "req_error_safe-9" not in repr(error.value) and "req_error_safe-9" not in caplog.text
    assert_no_canary_records(caplog)


@pytest.mark.parametrize(
    "headers", [[], [(b"X-Request-ID", b"bad id")], [(b"X-Request-ID", CANARY.encode())]]
)
def test_error_without_valid_provider_id_does_not_use_internal_id(monkeypatch, caplog, headers):
    _, _, call = post(monkeypatch, wire(status=401, headers=headers))
    with caplog.at_level(logging.DEBUG):
        with pytest.raises(ProviderError, match="provider_auth") as error:
            call()
    assert error.value.request_id is None
    assert_no_canary_records(caplog)


@pytest.mark.parametrize(
    "case",
    ["responses_refusal", "chat_truncated", "chat_invalid_usage", "bad_json", "embedding_overflow"],
)
def test_post_response_validation_errors_keep_the_validated_provider_id(case):
    s = spec()
    output = response()
    cls = ResponsesAdapter
    if case == "responses_refusal":
        output["output"][0]["content"] = [{"type": "refusal", "refusal": "SYNTHETIC"}]
    elif case.startswith("chat"):
        s = spec("OPENAI_CHAT_COMPLETIONS_V1")
        cls = ChatCompletionsAdapter
        output = chat_response()
        if case == "chat_truncated":
            output["choices"][0]["finish_reason"] = "length"
        else:
            output["usage"]["prompt_tokens"] = -1
    elif case == "bad_json":
        output["output"][0]["content"][0]["text"] = "not JSON"
    else:
        s = spec("OPENAI_EMBEDDINGS_V1")
        output = {"data": [{"index": 0, "embedding": [4e38, 0, 0]}]}
    t = RecordingTransport(output, s, "req_validation-9")
    with pytest.raises(ProviderError) as error:
        if case == "embedding_overflow":
            OpenAIEmbeddingsAdapter(s, credentials(s), t).embed(("SYNTHETIC",), budget=budget())
        else:
            cls(s, credentials(s), t).generate({}, kind="PLAN", budget=budget())
    assert error.value.request_id == "req_validation-9"
    assert "req_validation-9" not in repr(error.value)

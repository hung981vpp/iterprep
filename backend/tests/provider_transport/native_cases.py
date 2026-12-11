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

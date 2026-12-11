"""Real loopback TLS primitive tests. Production URL/DNS admission is never relaxed."""

import socket
import ssl
import time

import pytest

from app.agents.provider import ProviderError
from app.agents.provider_transport.network import Deadline, PinnedStream

from .fixtures import limits
from .tls_fixture import TLSServer


def stream(server, expected=None):
    sock = socket.create_connection((server.address, server.port), timeout=1)
    return PinnedStream(
        sock,
        expected or server.address,
        server.port,
        "provider.example",
        Deadline(time.monotonic() + 2),
        limits(),
    )


def test_actual_tls_peer_hostname_and_sni(tmp_path):
    with TLSServer(tmp_path) as server:
        s = stream(server)
        s.start_tls(server.client_context, server_hostname="provider.example", timeout=1)
        assert s.get_extra_info("server_addr") == (server.address, server.port)
        assert s.get_extra_info("ssl_object").server_hostname == "provider.example"
        assert server.sni == ["provider.example"]
        s.close()


@pytest.mark.parametrize("kind", ["wrong-host", "untrusted-ca", "expired"])
def test_actual_tls_rejects_bad_certificates_before_credentials(tmp_path, kind):
    with TLSServer(
        tmp_path,
        hostname="other.example" if kind == "wrong-host" else "provider.example",
        expired=kind == "expired",
    ) as server:
        s = stream(server)
        context = ssl.create_default_context() if kind == "untrusted-ca" else server.client_context
        with pytest.raises(ProviderError, match="provider_tls"):
            s.start_tls(context, server_hostname="provider.example", timeout=1)
        assert not server.requests


def test_actual_socket_peer_mismatch_closes_before_tls(tmp_path):
    with TLSServer(tmp_path) as server:
        with pytest.raises(ProviderError, match="provider_peer_mismatch"):
            stream(server, expected="93.184.216.34")
        assert not server.requests and not server.sni

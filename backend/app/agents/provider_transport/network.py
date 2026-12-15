"""HTTPCore network seam: numeric TCP pin, actual peer checks, hostname-verified TLS.

No IP fallback, proxy, reconnect retry, Unix socket or connection reuse. DNS wait is
bounded; a stalled OS lookup retains one of four daemon slots until it really finishes.
"""

import ipaddress
import queue
import select
import socket
import ssl
import threading
import time
from dataclasses import dataclass
from typing import Protocol

import httpcore

from app.agents.provider import ProviderError

from .contracts import Limits, PrivateEndpoint
from .tls import validate_context
from .urls import public_addresses


@dataclass(frozen=True)
class Deadline:
    end: float

    def left(self, cap: float) -> float:
        remaining = self.end - time.monotonic()
        if remaining <= 0:
            raise ProviderError("provider_timeout", True)
        return min(cap, remaining)


class Resolver(Protocol):
    def resolve(self, host: str, timeout: float) -> tuple[str, ...]: ...


class SystemResolver:
    def __init__(self):
        self._slots = threading.BoundedSemaphore(4)

    def resolve(self, host: str, timeout: float) -> tuple[str, ...]:
        until = time.monotonic() + timeout
        if not self._slots.acquire(timeout=timeout):
            raise ProviderError("provider_dns_busy", True)
        result = queue.Queue(maxsize=1)

        def lookup():
            try:
                rows = socket.getaddrinfo(
                    host,
                    443,
                    family=socket.AF_UNSPEC,
                    type=socket.SOCK_STREAM,
                    proto=socket.IPPROTO_TCP,
                )
                result.put(tuple(row[4][0] for row in rows))
            except OSError:
                result.put(None)
            finally:
                self._slots.release()

        try:
            threading.Thread(target=lookup, daemon=True, name="provider-dns").start()
        except RuntimeError:
            self._slots.release()
            raise ProviderError("provider_dns_busy", True) from None
        try:
            addresses = result.get(timeout=max(0, until - time.monotonic()))
        except queue.Empty:
            raise ProviderError("provider_timeout", True) from None
        if addresses is None:
            raise ProviderError("provider_dns_error", True)
        return addresses


SYSTEM_RESOLVER = SystemResolver()


class PinnedStream(httpcore.NetworkStream):
    def __init__(
        self, sock, address: str, port: int, host: str, deadline: Deadline, limits: Limits
    ):
        self.sock = sock
        self.address, self.port, self.host = address, port, host
        self.deadline, self.limits = deadline, limits
        self._head = bytearray()
        self._head_complete = False
        self._wire_bytes = 0
        self._tls = isinstance(sock, ssl.SSLSocket)
        self.verify_peer()

    def verify_peer(self):
        try:
            peer = self.sock.getpeername()
            valid = ipaddress.ip_address(peer[0]) == ipaddress.ip_address(self.address)
            if not valid or peer[1] != self.port:
                raise ValueError
        except (ValueError, OSError, TypeError):
            self.close()
            raise ProviderError("provider_peer_mismatch") from None

    def read(self, max_bytes: int, timeout: float | None = None) -> bytes:
        if self._tls:
            validate_context(self.sock.context)
        self.verify_peer()
        try:
            self.sock.settimeout(self.deadline.left(min(timeout or 30, self.limits.read_seconds)))
            data = self.sock.recv(min(max_bytes, 4096))
        except TimeoutError:
            raise ProviderError("provider_timeout", True) from None
        except OSError:
            raise ProviderError("provider_connection", True) from None
        self.deadline.left(self.limits.read_seconds)
        self._wire_bytes += len(data)
        if self._wire_bytes > self.limits.max_response_bytes + self.limits.max_header_bytes + 65536:
            raise ProviderError("provider_response_too_large")
        if not self._head_complete:
            self._head.extend(data)
            end = self._head.find(b"\r\n\r\n")
            size = end + 4 if end >= 0 else len(self._head)
            if size > self.limits.max_header_bytes:
                raise ProviderError("provider_headers_too_large")
            if end >= 0:
                # No Expect/Upgrade was sent. Reject unsolicited informational traffic.
                status = self._head.split(b"\r\n", 1)[0].split(b" ")
                if (
                    len(status) < 2
                    or status[0] not in (b"HTTP/1.0", b"HTTP/1.1")
                    or (len(status[1]) != 3 or not status[1].isdigit())
                ):
                    raise ProviderError("provider_protocol")
                if status[1].startswith(b"1"):
                    raise ProviderError("provider_protocol")
                self._head_complete = True
                self._head.clear()
        return data

    def write(self, buffer: bytes, timeout: float | None = None) -> None:
        if not self._tls:
            raise ProviderError("provider_tls_required")
        validate_context(self.sock.context)
        self.verify_peer()
        try:
            self.sock.settimeout(self.deadline.left(min(timeout or 30, self.limits.write_seconds)))
            self.sock.sendall(buffer)
        except TimeoutError:
            raise ProviderError("provider_timeout", True) from None
        except OSError:
            raise ProviderError("provider_connection", True) from None
        self.deadline.left(self.limits.write_seconds)

    def start_tls(self, ssl_context, server_hostname=None, timeout=None):
        try:
            validate_context(ssl_context)
            if self._tls or server_hostname != self.host:
                raise ProviderError("provider_tls_policy")
        except ProviderError:
            self.close()
            raise
        self.verify_peer()
        try:
            self.sock.settimeout(
                self.deadline.left(min(timeout or 30, self.limits.connect_seconds))
            )
            self.sock = ssl_context.wrap_socket(self.sock, server_hostname=self.host)
            self._tls = True
            self.verify_peer()
            self.deadline.left(self.limits.connect_seconds)
            return self
        except TimeoutError:
            self.close()
            raise ProviderError("provider_timeout", True) from None
        except (ssl.SSLError, OSError):
            self.close()
            raise ProviderError("provider_tls") from None

    def close(self):
        self.sock.close()

    def get_extra_info(self, info):
        if info == "ssl_object":
            return self.sock if self._tls else None
        if info == "server_addr":
            return self.sock.getpeername()
        if info == "is_readable":
            return bool(select.select([self.sock], [], [], 0)[0])
        return None


class PinnedBackend(httpcore.NetworkBackend):
    def __init__(
        self,
        host: str,
        resolver: Resolver,
        deadline: Deadline,
        limits: Limits,
        denied_networks: tuple[str, ...] = (),
        private_endpoint: PrivateEndpoint | None = None,
    ):
        self.private_endpoint = private_endpoint
        self.denied_networks = tuple(ipaddress.ip_network(n) for n in denied_networks)
        self.host, self.resolver, self.deadline, self.limits = host, resolver, deadline, limits

    def connect_tcp(self, host, port, timeout=None, local_address=None, socket_options=None):
        if host != self.host or port != 443 or local_address is not None or socket_options:
            raise ProviderError("provider_destination_mismatch")
        if host.endswith(".ts.net") and self.private_endpoint is None:
            raise ProviderError("provider_dns_rejected")
        values = self.resolver.resolve(host, self.deadline.left(self.limits.dns_seconds))
        if self.private_endpoint is None:
            addresses = public_addresses(values, self.limits.max_dns_addresses)
        else:
            from urllib.parse import urlsplit

            if host != urlsplit(self.private_endpoint.base_url).hostname:
                raise ProviderError("provider_destination_mismatch")
            try:
                addresses = tuple(sorted({str(ipaddress.ip_address(a)) for a in values}))
            except ValueError:
                raise ProviderError("provider_dns_rejected") from None
            if (
                not values
                or len(values) > self.limits.max_dns_addresses
                or set(addresses) != set(self.private_endpoint.peer_addresses)
            ):
                raise ProviderError("provider_dns_rejected")
        if any(ipaddress.ip_address(a) in n for a in addresses for n in self.denied_networks):
            raise ProviderError("provider_dns_rejected")
        self.deadline.left(self.limits.connect_seconds)
        # Choose once, deterministically. No fallback/re-resolution after failure.
        address = addresses[0]
        family = socket.AF_INET6 if ipaddress.ip_address(address).version == 6 else socket.AF_INET
        sock = socket.socket(family, socket.SOCK_STREAM, socket.IPPROTO_TCP)
        try:
            sock.settimeout(self.deadline.left(min(timeout or 30, self.limits.connect_seconds)))
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            sock.connect((address, 443))
            return PinnedStream(sock, address, 443, host, self.deadline, self.limits)
        except ProviderError:
            sock.close()
            raise
        except TimeoutError:
            sock.close()
            raise ProviderError("provider_timeout", True) from None
        except OSError:
            sock.close()
            raise ProviderError("provider_connection", True) from None

    def connect_unix_socket(self, *args, **kwargs):
        raise ProviderError("provider_destination_mismatch")

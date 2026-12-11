"""Deliberately narrow V1 URL grammar and public-address admission."""

import ipaddress
import re
from urllib.parse import urlsplit

from app.agents.provider import ProviderError


def canonical_url(value: str) -> str:
    try:
        if not isinstance(value, str) or not 1 <= len(value) <= 512:
            raise ValueError
        if any(ord(c) <= 32 or ord(c) >= 127 for c in value) or any(c in value for c in "\\%?#@"):
            raise ValueError
        parsed = urlsplit(value)
        if parsed.scheme != "https" or parsed.port not in (None, 443):
            raise ValueError
        host = parsed.hostname or ""
        if parsed.netloc.lower() not in (host, host + ":443"):
            raise ValueError
        labels = host.split(".")
        if (
            len(labels) < 2
            or len(host) > 253
            or any(
                not re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label)
                or label.startswith("xn--")
                for label in labels
            )
        ):
            raise ValueError
        if not re.fullmatch(r"[a-z]{2,63}", labels[-1]):
            raise ValueError
        if labels[-1] in ("local", "localhost", "internal", "invalid"):
            raise ValueError
        path = parsed.path.removesuffix("/")
        if path and not re.fullmatch(r"(?:/[A-Za-z0-9_-]+)+", path):
            raise ValueError
        return "https://" + host + path
    except (ValueError, TypeError):
        raise ProviderError("invalid_provider_url") from None


def public_addresses(values: tuple[str, ...], maximum: int) -> tuple[str, ...]:
    if not values or len(values) > maximum:
        raise ProviderError("provider_dns_rejected")
    addresses = []
    try:
        for value in values:
            address = ipaddress.ip_address(value)
            if (
                not address.is_global
                or address.is_multicast
                or address.is_reserved
                or address.is_unspecified
                or address.is_loopback
                or address.is_link_local
                or (
                    isinstance(address, ipaddress.IPv6Address)
                    and (
                        address.ipv4_mapped is not None
                        or address.sixtofour is not None
                        or address.teredo is not None
                        or address.scope_id is not None
                    )
                )
            ):
                raise ValueError
            addresses.append(address)
    except (ValueError, TypeError):
        raise ProviderError("provider_dns_rejected") from None
    return tuple(str(a) for a in sorted(set(addresses), key=lambda a: (a.version, int(a))))

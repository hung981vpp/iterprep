"""Synthetic exact peer permissions; never contact a real tailnet."""

import json
import time

import pytest
from pydantic import ValidationError

from app.agents.provider import ProviderError
from app.agents.provider_transport import network
from app.agents.provider_transport.contracts import (
    PrivateEndpoint,
    SecurityPolicy,
    private_endpoint,
)
from app.agents.provider_transport.network import Deadline, PinnedBackend

from .fixtures import limits, policy
from .test_transport import DNS

URL = "https://synthetic-node.synthetic-tailnet.ts.net/v1"
PEER = "100.64.0.7"


def grant(**overrides):
    return PrivateEndpoint.model_validate_json(
        json.dumps(
            {
                "base_url": URL,
                "purpose": "EMBEDDING",
                "peer_addresses": [PEER],
                **overrides,
            }
        )
    )


@pytest.mark.parametrize(
    "bad",
    [
        {"base_url": "https://provider.example/v1"},
        {"base_url": "https://synthetic-node.synthetic-tailnet.ts.net/v2/../v1"},
        {"purpose": "INGESTION"},
        {"peer_addresses": ["100.64.0.0/10"]},
        {"peer_addresses": ["127.0.0.1"]},
        {"peer_addresses": ["192.168.1.1"]},
        {"peer_addresses": ["169.254.169.254"]},
        {"peer_addresses": ["8.8.8.8"]},
        {"peer_addresses": ["::ffff:100.64.0.7"]},
        {"peer_addresses": [PEER, PEER]},
    ],
)
def test_only_exact_tailscale_provider_peers_can_be_signed(bad):
    with pytest.raises((ValidationError, ProviderError)):
        grant(**bad)


def test_all_security_guards_must_agree_and_destination_is_exact():
    p = policy()
    authorized = SecurityPolicy(
        **(p.model_dump() | {"allowed_base_urls": (URL,), "private_endpoints": (grant(),)})
    )
    assert private_endpoint(URL, "EMBEDDING", [authorized, authorized]) == grant()
    assert private_endpoint(URL, "EMBEDDING", [authorized, p]) is None
    assert private_endpoint(URL, "GENERATION", [authorized]) is None
    assert private_endpoint(URL.replace("/v1", "/v2"), "EMBEDDING", [authorized]) is None
    other = authorized.model_copy(
        update={"private_endpoints": (grant(peer_addresses=["100.64.0.8"]),)}
    )
    assert private_endpoint(URL, "EMBEDDING", [authorized, other]) is None


@pytest.mark.parametrize(
    "answers", [("100.64.0.8",), (PEER, "8.8.8.8"), (PEER, "127.0.0.1"), (), ("invalid",)]
)
def test_unexpected_dns_never_creates_socket(monkeypatch, answers):
    monkeypatch.setattr(
        network.socket, "socket", lambda *a: pytest.fail("DNS rejection must precede TCP")
    )
    backend = PinnedBackend(
        "synthetic-node.synthetic-tailnet.ts.net",
        DNS(answers),
        Deadline(time.monotonic() + 1),
        limits(),
        (),
        grant(),
    )
    with pytest.raises(ProviderError, match="provider_dns_rejected"):
        backend.connect_tcp("synthetic-node.synthetic-tailnet.ts.net", 443)


def test_private_dns_without_grant_and_denied_network_remain_blocked(monkeypatch):
    monkeypatch.setattr(
        network.socket, "socket", lambda *a: pytest.fail("No connection authorized")
    )
    for endpoint, denied in [(None, ()), (grant(), ("100.64.0.7/32",))]:
        backend = PinnedBackend(
            "synthetic-node.synthetic-tailnet.ts.net",
            DNS((PEER,)),
            Deadline(time.monotonic() + 1),
            limits(),
            denied,
            endpoint,
        )
        with pytest.raises(ProviderError, match="provider_dns_rejected"):
            backend.connect_tcp("synthetic-node.synthetic-tailnet.ts.net", 443)


def test_numeric_pin_and_peer_checked_before_tls_or_secret(monkeypatch):
    class Socket:
        def settimeout(self, *a):
            pass

        def setsockopt(self, *a):
            pass

        def connect(self, address):
            self.destination = address

        def getpeername(self):
            return ("100.64.0.8", 443)

        def close(self):
            self.closed = True

    sock = Socket()
    monkeypatch.setattr(network.socket, "socket", lambda *a: sock)
    backend = PinnedBackend(
        "synthetic-node.synthetic-tailnet.ts.net",
        DNS((PEER,)),
        Deadline(time.monotonic() + 1),
        limits(),
        (),
        grant(),
    )
    with pytest.raises(ProviderError, match="provider_peer_mismatch"):
        backend.connect_tcp("synthetic-node.synthetic-tailnet.ts.net", 443)
    assert sock.destination == (PEER, 443) and sock.closed


def test_signed_registry_requires_allowlisted_private_destination():
    from uuid import uuid4

    from app.agents.provider_configuration.policies import SecurityDocument

    raw = {
        "schema_version": 1,
        "kind": "SECURITY",
        "id": str(uuid4()),
        "policy_key": str(uuid4()),
        "version": 1,
        "environment": "isolated",
        "valid_from": 100,
        "valid_until": 200,
        "provenance": "SYNTHETIC",
        "allowed_base_urls": [URL],
        "allowed_profiles": ["STANDARD_V1"],
        "limits": limits().model_dump(),
        "denied_networks": [],
        "private_endpoints": [grant().model_dump(mode="json")],
    }
    assert SecurityDocument.model_validate_json(json.dumps(raw)).private_endpoints == (grant(),)
    raw["allowed_base_urls"] = ["https://unrelated.example/v1"]
    with pytest.raises(ValidationError):
        SecurityDocument.model_validate_json(json.dumps(raw))
    raw["allowed_base_urls"] = [URL]
    raw["private_endpoints"] *= 2
    with pytest.raises(ValidationError):
        SecurityDocument.model_validate_json(json.dumps(raw))


def test_tailnet_without_grant_cannot_escape_through_public_funnel_dns(monkeypatch):
    monkeypatch.setattr(
        network.socket, "socket", lambda *a: pytest.fail("No public Funnel fallback")
    )
    dns = DNS(("8.8.8.8",))
    backend = PinnedBackend(
        "synthetic-node.synthetic-tailnet.ts.net", dns, Deadline(time.monotonic() + 1), limits()
    )
    with pytest.raises(ProviderError, match="provider_dns_rejected"):
        backend.connect_tcp("synthetic-node.synthetic-tailnet.ts.net", 443)
    assert dns.calls == []


def test_binding_checks_all_denials_and_public_defaults_without_decryption():
    from types import SimpleNamespace

    from app.agents.provider_configuration.crypto import ControlError
    from app.agents.provider_runtime.resolver import ProviderResolver, runtime_private_endpoint

    p = policy()
    allowed = p.model_copy(update={"private_endpoints": (grant(),)})
    assert runtime_private_endpoint(URL, "EMBEDDING", [allowed, allowed]) == grant()
    assert runtime_private_endpoint("https://public.example/v1", "EMBEDDING", [p]) is None
    for guards in (
        [allowed, p],
        [allowed, allowed.model_copy(update={"denied_networks": ("100.64.0.0/10",)})],
    ):
        with pytest.raises(ControlError, match="private_endpoint_unavailable"):
            runtime_private_endpoint(URL, "EMBEDDING", guards)

    class Keys:
        def decrypt(self, *a):
            pytest.fail("Invalid private binding must reject before credential decryption")

    # Binding has already received validated typed signed policies; no network needed.
    security = SimpleNamespace(
        kind="SECURITY",
        id=allowed.ref.id,
        limits=allowed.limits,
        private_endpoints=(),
        denied_networks=(),
    )
    row = {
        "canonical_config": json.dumps(
            {
                "base_url": URL,
                "limits": limits().model_dump(),
                "security_policy_ref": allowed.ref.model_dump(mode="json"),
            }
        ),
        "purpose": "EMBEDDING",
        "security_id": allowed.ref.id,
    }
    context = {
        "provider": row,
        "job": {"deadline_at": "2030-01-01T00:00:00Z"},
        "credential": {},
        "now": "2029-01-01T00:00:00Z",
        "call": {},
    }
    with pytest.raises(ControlError, match="private_endpoint_unavailable"):
        ProviderResolver(Keys(), None).bind(
            context, [({"id": allowed.ref.id}, security), ({}, SimpleNamespace(kind="BUDGET"))]
        )


@pytest.mark.parametrize("purpose", ["GENERATION", "EMBEDDING"])
def test_private_grant_is_explicit_and_independent_per_purpose(purpose):
    from app.agents.provider_configuration.crypto import ControlError
    from app.agents.provider_runtime.resolver import runtime_private_endpoint

    base = policy()
    endpoint = grant(purpose=purpose)
    allowed = SecurityPolicy(
        **(base.model_dump() | {"allowed_base_urls": (URL,), "private_endpoints": (endpoint,)})
    )
    other_purpose = "EMBEDDING" if purpose == "GENERATION" else "GENERATION"
    assert runtime_private_endpoint(URL, purpose, [allowed, allowed]) == endpoint
    with pytest.raises(ControlError, match="private_endpoint_unavailable"):
        runtime_private_endpoint(URL, other_purpose, [allowed])
    with pytest.raises(ControlError, match="private_endpoint_unavailable"):
        runtime_private_endpoint(URL, purpose, [allowed, base])
    denied = allowed.model_copy(update={"denied_networks": ("100.64.0.7/32",)})
    with pytest.raises(ControlError, match="private_endpoint_unavailable"):
        runtime_private_endpoint(URL, purpose, [allowed, denied])

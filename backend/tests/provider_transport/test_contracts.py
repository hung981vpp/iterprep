import math
from dataclasses import replace
from uuid import UUID

import pytest
from pydantic import SecretStr, ValidationError

from app.agents.provider import ProviderError
from app.agents.provider_transport.contracts import BudgetPolicyRef, ProviderSpec, SecurityPolicyRef
from app.agents.provider_transport.urls import canonical_url, public_addresses

from .fixtures import credentials, limits, ref, spec


@pytest.mark.parametrize(
    "url",
    [
        "http://provider.example/v1",
        "https://user:pass@provider.example/v1",
        "https://127.0.0.1/v1",
        "https://2130706433/v1",
        "https://0x7f000001/v1",
        "https://[::1]/v1",
        "https://provider.example:80/v1",
        "https://provider.example/v1?",
        "https://provider.example/v1#",
        "https://provider.example./v1",
        "https://provider.example/v1/%2f",
        "https://provider.example/v1/../secret",
        "https://provider.example//v1",
        "https://provider.example/v1\\evil",
        " https://provider.example/v1",
        "https://provider.example/v1\n",
        "https://xn--attacker.example/v1",
        "https://provider.local/v1",
        "https://provider.example:0443/v1",
    ],
)
def test_invalid_urls(url):
    with pytest.raises(ProviderError, match="invalid_provider_url"):
        canonical_url(url)


def test_canonical_url_is_exact_and_does_not_drop_prefix():
    assert canonical_url("HTTPS://PROVIDER.EXAMPLE:443/v1/") == "https://provider.example/v1"
    assert canonical_url("https://provider.example/api/v1") == "https://provider.example/api/v1"


@pytest.mark.parametrize(
    "address",
    [
        "127.0.0.1",
        "10.0.0.1",
        "169.254.169.254",
        "100.100.100.200",
        "172.17.0.1",
        "192.168.1.1",
        "0.0.0.0",
        "224.0.0.1",
        "::1",
        "fc00::1",
        "fe80::1",
        "::ffff:8.8.8.8",
        "2002:0808:0808::1",
        "2001:db8::1",
        "not-an-ip",
    ],
)
def test_mixed_answers_reject_entire_result(address):
    with pytest.raises(ProviderError, match="provider_dns_rejected"):
        public_addresses(("93.184.216.34", address), 16)


def test_public_addresses_deterministic_and_bounded():
    assert public_addresses(("8.8.8.8", "1.1.1.1", "8.8.8.8"), 3) == ("1.1.1.1", "8.8.8.8")
    for values in ((), ("8.8.8.8",) * 4):
        with pytest.raises(ProviderError):
            public_addresses(values, 3)


@pytest.mark.parametrize(
    "change",
    [
        {"version": 0},
        {"version": True},
        {"sha256": "bad"},
        {"environment": ""},
        {"surprise": 1},
    ],
)
def test_reference_validation(change):
    data = ref().model_dump()
    data.update(change)
    with pytest.raises(ValidationError):
        type(ref())(**data)


def test_references_are_frozen_and_typed():
    with pytest.raises(ValidationError):
        ref().version = 2
    with pytest.raises(ValidationError):
        spec(security_ref=ref(BudgetPolicyRef, 2))
    with pytest.raises(ValidationError):
        spec(security_ref=ref(SecurityPolicyRef, 2).model_copy(update={"environment": "other"}))


@pytest.mark.parametrize("value", [0, -1, True, math.nan, math.inf])
def test_limits_reject_invalid_numbers(value):
    with pytest.raises(ValidationError):
        limits(read_seconds=value)


@pytest.mark.parametrize(
    "change",
    [
        {"purpose": "EMBEDDING"},
        {"dimensions": 3},
        {"model": ""},
        {"bearer_mode": "PROHIBITED"},
        {"profile": "XINGCHI_RESPONSES_V1"},
    ],
)
def test_provider_contract_rejects_mismatch(change):
    with pytest.raises(ValidationError):
        spec(**change)


@pytest.mark.parametrize(
    "field,value",
    [
        ("id", UUID(int=90)),
        ("purpose", "EMBEDDING"),
        ("base_url", "https://other.example/v1"),
        ("provider_ref", ref(number=90)),
        ("bearer", SecretStr("SYNTHETIC\r\ninjection")),
        ("bearer", None),
        ("vendor", SecretStr("SYNTHETIC-vendor")),
    ],
)
def test_credential_identity_header_and_purpose_isolation(field, value):
    s = spec()
    with pytest.raises(ProviderError):
        replace(credentials(s), **{field: value}).headers(s)
    assert "SYNTHETIC-canary-token" not in repr(credentials(s))


def test_vendor_boundary_is_explicit_not_a_gateway_capability_claim():
    s = spec(
        base_url="https://api.xingchiapi.com/v1",
        model="gpt-6-luna",
        profile="XINGCHI_RESPONSES_V1",
        bearer_mode="PROHIBITED",
    )
    c = credentials(s, bearer=None, vendor=SecretStr("SYNTHETIC-vendor"))
    assert c.headers(s) == [(b"x-openai-actor-authorization", b"SYNTHETIC-vendor")]
    with pytest.raises(ProviderError):
        credentials(s, vendor=SecretStr("SYNTHETIC-vendor")).headers(s)
    for change in (
        {"base_url": "https://other.example/v1"},
        {"profile": "STANDARD_V1"},
        {"adapter": "OPENAI_CHAT_COMPLETIONS_V1", "chat_token_parameter": "max_tokens"},
    ):
        data = s.model_dump()
        data.update(change)
        with pytest.raises(ValidationError):
            ProviderSpec(**data)

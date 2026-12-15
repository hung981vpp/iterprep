"""Synthetic AEAD, integrity token and signed policy regression tests."""

import copy
import json
from uuid import uuid4

import pytest
from pydantic import SecretStr

from app.agents.provider_configuration.crypto import ControlError, Keyrings, decode, encode


def key_files(path):
    import os

    for kind in ("kek", "integrity"):
        file = path / f"{kind}.json"
        file.write_text(json.dumps({"current": "one", "keys": {"one": encode(os.urandom(32))}}))
        file.chmod(0o600)
    return Keyrings(str(path))


@pytest.fixture
def vault(tmp_path):
    return key_files(tmp_path)


def binding():
    return dict(
        credential_id=str(uuid4()),
        provider_key=str(uuid4()),
        purpose="GENERATION",
        base_url="https://example.invalid/v1",
        environment="synthetic",
        format=1,
    )


def test_encryption_randomness_and_round_trip(vault):
    b = binding()
    a = vault.encrypt(b, SecretStr("SYNTHETIC_A"), None)
    other = vault.encrypt(b, SecretStr("SYNTHETIC_A"), None)
    assert a["ciphertext"] != other["ciphertext"] and a["nonce"] != other["nonce"]
    assert a["wrap_nonce"] != a["nonce"]
    assert vault.decrypt(a, b) == {"bearer": "SYNTHETIC_A", "vendor": None}


@pytest.mark.parametrize(
    "field", ["credential_id", "provider_key", "purpose", "base_url", "environment", "format"]
)
def test_destination_aad_tampering(vault, field):
    b = binding()
    e = vault.encrypt(b, SecretStr("SYNTHETIC"), None)
    altered = {**b, field: "tampered"}
    with pytest.raises(ControlError):
        vault.decrypt(e, altered)
    e["binding"] = altered
    with pytest.raises(ControlError):
        vault.decrypt(e, altered)


@pytest.mark.parametrize("field", ["ciphertext", "nonce", "wrapped_dek", "wrap_nonce"])
def test_ciphertext_tag_nonce_tampering(vault, field):
    b = binding()
    e = vault.encrypt(b, SecretStr("SYNTHETIC"), None)
    raw = bytearray(decode(e[field]))
    raw[-1] ^= 1
    e[field] = encode(bytes(raw))
    with pytest.raises(ControlError):
        vault.decrypt(e, b)


def test_rewrap_preserves_ciphertext_binding_and_identity(vault):
    import os

    b = binding()
    e = vault.encrypt(b, SecretStr("SYNTHETIC"), None)
    file = vault.directory / "kek.json"
    r = json.loads(file.read_bytes())
    r["current"] = "two"
    r["keys"]["two"] = encode(os.urandom(32))
    file.write_text(json.dumps(r))
    wrapper = {k: v for k, v in e.items() if k not in ("ciphertext", "nonce", "algorithm")}
    changed = {**e, **vault.rewrap(wrapper)}
    assert (
        changed["kek_version"] == "two"
        and changed["ciphertext"] == e["ciphertext"]
        and changed["binding"] == b
    )
    assert vault.decrypt(changed, b) == vault.decrypt(e, b)


@pytest.mark.parametrize("kind", ["missing", "wrong"])
def test_kek_unavailable(vault, kind):
    b = binding()
    e = vault.encrypt(b, SecretStr("SYNTHETIC"), None)
    if kind == "missing":
        (vault.directory / "kek.json").unlink()
    else:
        e["kek_version"] = "absent"
    with pytest.raises(ControlError):
        vault.decrypt(e, b)


def test_token_domain_separation_and_retained_keys(vault):
    body = {"id": str(uuid4())}
    token = vault.token("cursor-v1", body)
    assert vault.untoken("cursor-v1", token) == body
    with pytest.raises(ControlError):
        vault.untoken("impact-v1", token)
    modified = copy.deepcopy(json.loads(decode(token)))
    modified["value"]["id"] = str(uuid4())
    with pytest.raises(ControlError):
        vault.untoken("cursor-v1", encode(json.dumps(modified).encode()))

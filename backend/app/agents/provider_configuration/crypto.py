"""Vetted envelope encryption and domain-separated control-plane integrity tokens.

Key files are operator mounts, never database rows or HTTP input. No global key cache:
atomic directory-file replacement is visible to the next command. Python does not
promise zeroization. Only A3's authorized resolver may expose plaintext to a worker.
"""

import base64
import hashlib
import hmac
import json
import os
import stat
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from pydantic import SecretStr


class ControlError(Exception):
    def __init__(self, code: str, status: int = 409):
        self.code, self.status = code, status
        super().__init__(code)


def canonical(value) -> bytes:
    return json.dumps(
        value, sort_keys=True, separators=(",", ":"), ensure_ascii=True, allow_nan=False
    ).encode("ascii")


def sha(value) -> str:
    return hashlib.sha256(canonical(value)).hexdigest()


def encode(value: bytes) -> str:
    return base64.b64encode(value).decode("ascii")


def decode(value: str) -> bytes:
    return base64.b64decode(value, validate=True)


def read_private_json(path: Path) -> dict:
    try:
        info = path.stat()
        if path.is_symlink() or not stat.S_ISREG(info.st_mode) or info.st_size > 65536:
            raise ValueError()
        if os.name == "posix" and info.st_mode & 0o077:
            raise ValueError()
        data = json.loads(path.read_bytes())
        if not isinstance(data, dict):
            raise ValueError()
        return data
    except (OSError, ValueError, TypeError):
        raise ControlError("key_material_unavailable", 503) from None


class Keyrings:
    def __init__(self, directory: str):
        self.directory = Path(directory) if directory else None

    def ring(self, kind: str):
        if self.directory is None or kind not in ("kek", "integrity"):
            raise ControlError("key_material_unavailable", 503)
        data = read_private_json(self.directory / f"{kind}.json")
        try:
            current = data["current"]
            keys = {k: decode(v) for k, v in data["keys"].items()}
            if current not in keys or any(len(k) != 32 for k in keys.values()):
                raise ValueError()
            return current, keys
        except (KeyError, ValueError, TypeError):
            raise ControlError("key_material_unavailable", 503) from None

    def mac(self, domain: str, value, version: str | None = None) -> tuple[str, str]:
        current, keys = self.ring("integrity")
        version = version or current
        if version not in keys:
            raise ControlError("receipt_key_unavailable", 503)
        message = domain.encode("ascii") + b"\0" + canonical(value)
        return version, hmac.new(keys[version], message, hashlib.sha256).hexdigest()

    def token(self, domain: str, value) -> str:
        version, digest = self.mac(domain, value)
        return encode(canonical({"key": version, "value": value, "mac": digest}))

    def untoken(self, domain: str, token: str):
        try:
            data = json.loads(decode(token))
            _, digest = self.mac(domain, data["value"], data["key"])
            if set(data) != {"key", "value", "mac"} or not hmac.compare_digest(digest, data["mac"]):
                raise ValueError()
            return data["value"]
        except (ValueError, KeyError, TypeError):
            raise ControlError("invalid_confirmation_token", 422) from None

    def encrypt(self, binding: dict, bearer: SecretStr | None, vendor: SecretStr | None) -> dict:
        version, keys = self.ring("kek")
        dek, nonce, wrap_nonce = os.urandom(32), os.urandom(12), os.urandom(12)
        payload = canonical(
            {
                "bearer": bearer.get_secret_value() if bearer else None,
                "vendor": vendor.get_secret_value() if vendor else None,
            }
        )
        aad = canonical(binding)
        return {
            "ciphertext": encode(AESGCM(dek).encrypt(nonce, payload, aad)),
            "nonce": encode(nonce),
            "wrapped_dek": encode(
                AESGCM(keys[version]).encrypt(
                    wrap_nonce, dek, b"DEK_WRAP_V1\0" + aad + version.encode()
                )
            ),
            "wrap_nonce": encode(wrap_nonce),
            "kek_version": version,
            "binding": binding,
            "algorithm": "AES_256_GCM_V1",
        }

    def unwrap_dek(self, envelope: dict) -> bytes:
        try:
            _, keys = self.ring("kek")
            version = envelope["kek_version"]
            return AESGCM(keys[version]).decrypt(
                decode(envelope["wrap_nonce"]),
                decode(envelope["wrapped_dek"]),
                b"DEK_WRAP_V1\0" + canonical(envelope["binding"]) + version.encode(),
            )
        except ControlError:
            raise
        except Exception:
            raise ControlError("credential_integrity_failure", 503) from None

    def decrypt(self, envelope: dict, binding: dict) -> dict:
        # Internal primitive only. There is deliberately no HTTP/SQL plaintext endpoint.
        try:
            if envelope["binding"] != binding or envelope["algorithm"] != "AES_256_GCM_V1":
                raise ValueError()
            dek = self.unwrap_dek(envelope)
            return json.loads(
                AESGCM(dek).decrypt(
                    decode(envelope["nonce"]), decode(envelope["ciphertext"]), canonical(binding)
                )
            )
        except ControlError:
            raise
        except Exception:
            raise ControlError("credential_integrity_failure", 503) from None

    def rewrap(self, wrapper: dict) -> dict:
        # Operator command reads only this wrapper + AAD, never credential ciphertext.
        dek = self.unwrap_dek(wrapper)
        version, keys = self.ring("kek")
        nonce = os.urandom(12)
        return {
            "wrapped_dek": encode(
                AESGCM(keys[version]).encrypt(
                    nonce, dek, b"DEK_WRAP_V1\0" + canonical(wrapper["binding"]) + version.encode()
                )
            ),
            "wrap_nonce": encode(nonce),
            "kek_version": version,
        }

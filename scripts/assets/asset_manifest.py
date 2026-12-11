"""Strict public client-asset manifest; no SDK or credentials required."""

import hashlib
import json
import re
from pathlib import Path, PurePosixPath
from urllib.parse import quote

REPO = Path(__file__).resolve().parents[2]
DEFAULT_MANIFEST = REPO / "assets/manifest.json"
BUCKET = "iterprep-assets"
PUBLIC_BASE = "https://assets.tracnghiem247.click"
SCHEME = "iterprep-assets-sha256-v1"
MAX_BYTES = 64 * 1024 * 1024
TYPES = {
    ".png": "image/png",
    ".svg": "image/svg+xml",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".gif": "image/gif",
    ".webp": "image/webp",
    ".avif": "image/avif",
    ".ico": "image/x-icon",
    ".bmp": "image/bmp",
    ".tif": "image/tiff",
    ".tiff": "image/tiff",
}


class AssetError(Exception):
    pass


def object_key(path, digest):
    return f"iterprep/assets/v1/sha256/{digest}/{path}"


def validate_path(value):
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_./@+-]+", value):
        raise AssetError("Invalid portable asset path")
    path = PurePosixPath(value)
    reserved = {
        "CON",
        "PRN",
        "AUX",
        "NUL",
        *(f"COM{i}" for i in range(1, 10)),
        *(f"LPT{i}" for i in range(1, 10)),
    }
    if (
        path.as_posix() != value
        or path.is_absolute()
        or path.parts[0] not in ("mobile", "admin_web")
        or len(path.parts) < 2
        or any(
            p in (".", "..") or p.endswith(".") or p.split(".")[0].upper() in reserved
            for p in path.parts
        )
        or path.suffix.lower() not in TYPES
    ):
        raise AssetError("Asset path escapes supported portable image scope")
    return path


def validate(value):
    if (
        set(value)
        != {
            "schema_version",
            "bucket",
            "public_base_url",
            "key_scheme",
            "asset_count",
            "total_size_bytes",
            "files",
        }
        or type(value["schema_version"]) is not int
        or value["schema_version"] != 1
        or value["bucket"] != BUCKET
        or value["public_base_url"] != PUBLIC_BASE
        or value["key_scheme"] != SCHEME
        or not isinstance(value["files"], list)
        or not 0 < len(value["files"]) <= 10000
    ):
        raise AssetError("Unsupported asset manifest or public bucket/base URL")
    paths, keys = set(), set()
    for entry in value["files"]:
        if set(entry) != {"local_path", "object_key", "size_bytes", "sha256", "content_type"}:
            raise AssetError("Invalid manifest entry schema")
        path = validate_path(entry["local_path"])
        if (
            type(entry["size_bytes"]) is not int
            or not 0 < entry["size_bytes"] <= MAX_BYTES
            or not isinstance(entry["sha256"], str)
            or not re.fullmatch(r"[0-9a-f]{64}", entry["sha256"])
            or entry["object_key"] != object_key(entry["local_path"], entry["sha256"])
            or entry["content_type"] != TYPES[path.suffix.lower()]
            or entry["local_path"].casefold() in paths
            or entry["object_key"] in keys
        ):
            raise AssetError("Invalid, conflicting or duplicate immutable asset entry")
        paths.add(entry["local_path"].casefold())
        keys.add(entry["object_key"])
    if (
        type(value["asset_count"]) is not int
        or value["asset_count"] != len(value["files"])
        or type(value["total_size_bytes"]) is not int
        or value["total_size_bytes"] != sum(e["size_bytes"] for e in value["files"])
    ):
        raise AssetError("Manifest inventory totals do not match its entries")
    return value


def load(path=DEFAULT_MANIFEST):
    if path.stat().st_size > 4 * 1024 * 1024:
        raise AssetError("Manifest exceeds size bound")
    return validate(json.loads(path.read_text(encoding="utf-8")))


def destination(root, entry):
    root = root.resolve(strict=True)
    relative = validate_path(entry["local_path"])
    result = root.joinpath(*relative.parts)
    current = root
    for part in relative.parts:
        current /= part
        if current.is_symlink():
            raise AssetError("Refusing a symlink asset destination")
    if not result.resolve().is_relative_to(root) or result.exists() and not result.is_file():
        raise AssetError("Asset destination must stay inside its checkout")
    return result


def verify_bytes(data, entry):
    if len(data) != entry["size_bytes"] or hashlib.sha256(data).hexdigest() != entry["sha256"]:
        raise AssetError("Asset size/SHA-256 mismatch: " + entry["local_path"])
    return data


def local_bytes(root, entry):
    path = destination(root, entry)
    if path.stat().st_size != entry["size_bytes"]:
        raise AssetError("Local asset size mismatch: " + entry["local_path"])
    return verify_bytes(path.read_bytes(), entry)


def public_url(entry):
    return PUBLIC_BASE + "/" + quote(entry["object_key"], safe="/")

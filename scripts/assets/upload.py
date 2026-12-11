"""Local-only public R2 upload: dry-run by default; --apply is an operator action."""

import argparse
import base64
import hashlib
import os
import re
import sys
from pathlib import Path

from asset_manifest import (
    BUCKET,
    DEFAULT_MANIFEST,
    REPO,
    AssetError,
    load,
    local_bytes,
    validate,
    verify_bytes,
)

CREDENTIAL_KEYS = (
    "R2_ASSETS_ENDPOINT",
    "R2_ASSETS_ACCESS_KEY_ID",
    "R2_ASSETS_SECRET_ACCESS_KEY",
)


def apply_credentials(root, env):
    """Read only missing upload settings from assets/.env; never mutate process env."""
    values = {key: env[key] for key in CREDENTIAL_KEYS if key in env}
    if len(values) == len(CREDENTIAL_KEYS):
        return values
    try:
        with (Path(root) / "assets" / ".env").open(encoding="utf-8-sig") as stream:
            text = stream.read(65537)
    except FileNotFoundError:
        return values
    if len(text) > 65536:
        raise AssetError("Asset credential file exceeds size limit")
    seen = set()
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("export "):
            line = line[7:].lstrip()
        key, separator, value = line.partition("=")
        key = key.strip()
        if key not in CREDENTIAL_KEYS or key in env:
            continue
        # A deliberately small literal dotenv subset: no expansion, escapes or execution.
        match = re.fullmatch(r"(?:\"([^\"]*)\"|'([^']*)'|([^\s#\"']*))\s*(?:#.*)?", value.strip())
        if not separator or not match or key in seen:
            raise AssetError("Invalid asset credential file syntax")
        seen.add(key)
        values[key] = next(part for part in match.groups() if part is not None)
    return values


def r2_client(env):
    endpoint = env["R2_ASSETS_ENDPOINT"]
    key, secret = env["R2_ASSETS_ACCESS_KEY_ID"], env["R2_ASSETS_SECRET_ACCESS_KEY"]
    if (
        not re.fullmatch(r"https://[0-9a-f]{32}\.r2\.cloudflarestorage\.com", endpoint)
        or not key
        or not secret
    ):
        raise AssetError("Explicit public-assets R2 credentials/endpoint required")
    # Lazy SDK import: dry-run/download never need boto3, env credentials or instance metadata.
    import boto3
    from botocore.config import Config

    return boto3.client(
        "s3",
        endpoint_url=endpoint,
        region_name="auto",
        aws_access_key_id=key,
        aws_secret_access_key=secret,
        config=Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
            connect_timeout=5,
            read_timeout=20,
            retries={"total_max_attempts": 1},
            request_checksum_calculation="when_required",
        ),
    )


def read_back(client, entry):
    response = client.get_object(Bucket=BUCKET, Key=entry["object_key"])
    body = response["Body"]
    try:
        data = body.read(entry["size_bytes"] + 1)
    finally:
        body.close()
    verify_bytes(data, entry)
    if (
        response.get("Metadata", {}).get("sha256") != entry["sha256"]
        or response.get("ContentType") != entry["content_type"]
    ):
        raise AssetError("Immutable R2 metadata conflict")


def upload(root, manifest, *, apply=False, client_factory=None):
    validate(manifest)
    # Validate the COMPLETE local inventory before constructing a client or making any request.
    contents = [(entry, local_bytes(root, entry)) for entry in manifest["files"]]
    summary = {
        "dry_run": not apply,
        "file_count": len(contents),
        "total_bytes": sum(len(data) for _, data in contents),
        "uploaded": 0,
        "existing_verified": 0,
    }
    if not apply:
        for entry, _ in contents:
            print(
                f"DRY-RUN {entry['local_path']} -> {entry['object_key']} "
                f"({entry['size_bytes']} bytes)"
            )
        return summary
    if os.environ.get("CI", "").lower() in ("1", "true"):
        raise AssetError("Live asset upload is local-operator-only, not a CI action")
    client = client_factory() if client_factory else r2_client(apply_credentials(root, os.environ))
    for entry, data in contents:
        existed = False
        try:
            client.put_object(
                Bucket=BUCKET,
                Key=entry["object_key"],
                Body=data,
                ContentType=entry["content_type"],
                CacheControl="public, max-age=31536000, immutable",
                ContentMD5=base64.b64encode(
                    hashlib.md5(data, usedforsecurity=False).digest()
                ).decode(),
                Metadata={"sha256": entry["sha256"]},
                IfNoneMatch="*",
            )
        except Exception as error:
            if str(getattr(error, "response", {}).get("Error", {}).get("Code")) not in (
                "412",
                "PreconditionFailed",
            ):
                raise AssetError("R2 upload failed; no overwrite attempted") from None
            existed = True
        read_back(client, entry)  # Hash actual object bytes, never trust metadata alone.
        summary["existing_verified" if existed else "uploaded"] += 1
        print(("EXISTING VERIFIED " if existed else "UPLOADED VERIFIED ") + entry["local_path"])
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--root", type=Path, default=REPO)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--dry-run", action="store_true", help="Default; no SDK/client/network/credentials"
    )
    mode.add_argument(
        "--apply", action="store_true", help="LIVE UPLOAD: requires separate operator authorization"
    )
    args = parser.parse_args()
    try:
        print(upload(args.root, load(args.manifest), apply=args.apply))
    except Exception:
        print("Asset upload FAILED (details/credentials suppressed)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

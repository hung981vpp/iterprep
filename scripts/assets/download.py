"""Restore byte-identical public assets on Windows/Linux; never needs R2 credentials."""

import argparse
import os
import sys
import tempfile
import urllib.request
from pathlib import Path

from asset_manifest import (
    DEFAULT_MANIFEST,
    REPO,
    AssetError,
    destination,
    load,
    local_bytes,
    public_url,
    validate,
    verify_bytes,
)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kwargs):
        return None


def public_get(entry):
    request = urllib.request.Request(
        public_url(entry),
        headers={
            "Accept": "application/octet-stream",
            "Accept-Encoding": "identity",
            "User-Agent": "IterPrep-asset-restore/1",
        },
    )
    try:
        with urllib.request.build_opener(NoRedirect).open(request, timeout=20) as response:
            if (
                response.status != 200
                or response.headers.get("Content-Encoding", "identity") != "identity"
                or response.headers.get("Content-Length") is not None
                and int(response.headers["Content-Length"]) != entry["size_bytes"]
            ):
                raise AssetError("Unexpected public asset response")
            return response.read(entry["size_bytes"] + 1)
    except Exception:
        raise AssetError("Public asset request failed: " + entry["local_path"]) from None


def write_verified(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".iterprep-asset-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def restore(
    root,
    manifest,
    *,
    app=None,
    include=(),
    repair=False,
    verify_public=False,
    require_missing=False,
    fetch=public_get,
):
    validate(manifest)
    extra_paths = set(include)
    if extra_paths - {e["local_path"] for e in manifest["files"]}:
        raise AssetError("Additional asset must already exist in the approved manifest")
    selected = [
        e
        for e in manifest["files"]
        if not app or e["local_path"].startswith(app + "/") or e["local_path"] in extra_paths
    ]
    if require_missing and (
        repair or verify_public or any(destination(root, e).exists() for e in selected)
    ):
        raise AssetError(
            "Fresh restore requires all selected images absent and no repair/public-only mode"
        )
    summary = {"verified_local": 0, "downloaded": 0, "verified_public": 0}
    for entry in selected:
        path = destination(root, entry)
        if path.exists() and not verify_public:
            try:
                local_bytes(root, entry)
                summary["verified_local"] += 1
                continue
            except AssetError:
                if not repair:
                    raise AssetError(
                        "Local image differs; preserve edits or explicitly use --repair: "
                        + entry["local_path"]
                    ) from None
        # Bound, verify in memory BEFORE writing any image bytes to disk.
        data = verify_bytes(fetch(entry), entry)
        if verify_public:
            summary["verified_public"] += 1
        else:
            destination(root, entry)  # Recheck symlinks/containment before atomic installation.
            if path.exists() and not repair:
                local_bytes(root, entry)  # Preserve edits made while the request was in flight.
                summary["verified_local"] += 1
                continue
            write_verified(path, data)
            summary["downloaded"] += 1
        print(("PUBLIC VERIFIED " if verify_public else "RESTORED ") + entry["local_path"])
    if require_missing and summary["downloaded"] != len(selected):
        raise AssetError("Fresh restore must download every selected image")
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--root", type=Path, default=REPO)
    parser.add_argument("--app", choices=("mobile", "admin_web"))
    parser.add_argument(
        "--include",
        action="append",
        default=[],
        help="Also restore an existing manifest path shared with another client",
    )
    parser.add_argument(
        "--repair",
        action="store_true",
        help="Explicitly replace mismatching local files after remote verification",
    )
    parser.add_argument(
        "--verify-public",
        action="store_true",
        help="Fetch and verify all public URLs without writing files",
    )
    parser.add_argument(
        "--require-missing",
        action="store_true",
        help="Require all selected images absent, then download every image (CI guard)",
    )
    args = parser.parse_args()
    try:
        summary = restore(
            args.root,
            load(args.manifest),
            app=args.app,
            include=args.include,
            repair=args.repair,
            verify_public=args.verify_public,
            require_missing=args.require_missing,
        )
        print("Assets PASS: " + ", ".join(f"{k}={v}" for k, v in summary.items()))
    except AssetError as error:
        # AssetError messages are owned by this tool and contain only fixed text/public paths.
        print("Asset restoration FAILED: " + str(error), file=sys.stderr)
        return 1
    except Exception:
        print(
            "Asset restoration FAILED; no unverified bytes installed (details suppressed)",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

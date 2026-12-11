"""Validate manifest-owned R2 images and prevent image blobs from entering Git."""

import argparse
import subprocess
import sys
from pathlib import Path

from asset_manifest import REPO, TYPES, AssetError, load, local_bytes

BEGIN = "# BEGIN IterPrep R2 managed image paths"
END = "# END IterPrep R2 managed image paths"
# Unsupported image formats must not bypass the Git guard either.
IMAGE_SUFFIXES = set(TYPES) | {".apng", ".jfif", ".jpe", ".jxl", ".heic", ".heif", ".icns", ".psd"}


def git_images(root, *, untracked=False):
    flags = ["--others", "--exclude-standard"] if untracked else ["--cached"]
    files = subprocess.check_output(
        ["git", "ls-files", *flags, "-z", "--", "mobile", "admin_web"], cwd=root
    )
    return sorted(
        p
        for p in files.decode("utf-8").split("\0")
        if p and Path(p).suffix.lower() in IMAGE_SUFFIXES
    )


def tracked_images(root):
    return git_images(root)


def build(root):
    # Manifest bytes are authoritative; never rebuild it from the now-empty image index.
    value = load(root / "assets/manifest.json")
    tracked = tracked_images(root)
    if tracked:
        raise AssetError("Image files must not be tracked in Git: " + ", ".join(tracked))
    approved = {e["local_path"] for e in value["files"]}
    unknown = [name for name in git_images(root, untracked=True) if name not in approved]
    if unknown:
        raise AssetError(
            "Images require the manifest/upload/ignore workflow: " + ", ".join(unknown)
        )
    return value


def verify_local(root, value):
    for entry in value["files"]:
        local_bytes(root, entry)


def ignore_block(value):
    return BEGIN + "\n" + "\n".join("/" + e["local_path"] for e in value["files"]) + "\n" + END


def report(value):
    lines = [
        "# IterPrep R2-managed image inventory",
        "",
        "Images are untracked and ignored locally; restore from public R2 before Flutter commands.",
        "",
        f"{value['asset_count']} paths; {value['total_size_bytes']:,} bytes; "
        f"{len({e['sha256'] for e in value['files']})} unique contents. "
        "Each path has its own immutable key.",
        "",
        "Full keys/checksums: [assets/manifest.json](../assets/manifest.json).",
        "",
        "| Local path | Bytes | SHA-256 |",
        "|---|---:|---|",
    ]
    lines += [
        f"| `{e['local_path']}` | {e['size_bytes']} | `{e['sha256']}` |" for e in value["files"]
    ]
    return "\n".join(lines) + "\n"


def metadata(root, value, *, write=False):
    ignore = root / ".gitignore"
    text = ignore.read_text(encoding="utf-8")
    if text.count(BEGIN) != 1 or text.count(END) != 1:
        raise AssetError("Exactly one managed image ignore block is required")
    start, end_marker = text.index(BEGIN), text.index(END)
    end = end_marker + len(END)
    if end_marker < start:
        raise AssetError("Invalid managed image ignore block")
    target = root / "docs/asset-inventory.md"
    if write:
        ignore.write_bytes((text[:start] + ignore_block(value) + text[end:]).encode("utf-8"))
        target.write_bytes(report(value).encode("utf-8"))
    elif text[start:end] != ignore_block(value) or target.read_text(encoding="utf-8") != report(
        value
    ):
        raise AssetError("Generated inventory/ignore metadata differs; review --write-metadata")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--check", action="store_true", help="Read-only validation (also the default)"
    )
    mode.add_argument(
        "--write-metadata",
        action="store_true",
        help="Refresh report/ignore block from approved manifest only",
    )
    parser.add_argument(
        "--verify-local",
        action="store_true",
        help="Require every local asset and verify its SHA-256",
    )
    args = parser.parse_args()
    try:
        value = build(REPO)
        if args.verify_local:
            verify_local(REPO, value)
        metadata(REPO, value, write=args.write_metadata)
        print(
            f"Inventory PASS: {value['asset_count']} R2-managed files, "
            f"{value['total_size_bytes']} bytes; tracked images=0; "
            f"local verification={'complete' if args.verify_local else 'not requested'}"
        )
    except Exception:
        print("R2 inventory validation FAILED (manifest/images/index unchanged)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

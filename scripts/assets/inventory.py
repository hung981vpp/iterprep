"""Prepare/validate the Git-tracked image inventory; never untrack or change images."""

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path

from asset_manifest import (
    BUCKET,
    DEFAULT_MANIFEST,
    PUBLIC_BASE,
    REPO,
    SCHEME,
    TYPES,
    object_key,
    validate,
)

BEGIN = "# BEGIN IterPrep R2 managed image paths"
END = "# END IterPrep R2 managed image paths"


def tracked_images(root):
    files = subprocess.check_output(["git", "ls-files", "-z", "mobile", "admin_web"], cwd=root)
    return sorted(
        p for p in files.decode("utf-8").split("\0") if p and Path(p).suffix.lower() in TYPES
    )


def build(root):
    entries = []
    for name in tracked_images(root):
        # Git index bytes are canonical; reject uncommitted or line-ending-altered image bytes.
        data = subprocess.check_output(["git", "show", ":" + name], cwd=root)
        if (root / name).read_bytes() != data:
            raise ValueError("Image worktree differs from Git index: " + name)
        digest = hashlib.sha256(data).hexdigest()
        entries.append(
            {
                "local_path": name,
                "object_key": object_key(name, digest),
                "size_bytes": len(data),
                "sha256": digest,
                "content_type": TYPES[Path(name).suffix.lower()],
            }
        )
    return validate(
        {
            "schema_version": 1,
            "bucket": BUCKET,
            "public_base_url": PUBLIC_BASE,
            "key_scheme": SCHEME,
            "asset_count": len(entries),
            "total_size_bytes": sum(e["size_bytes"] for e in entries),
            "files": entries,
        }
    )


def ignore_block(value):
    return BEGIN + "\n" + "\n".join("/" + e["local_path"] for e in value["files"]) + "\n" + END


def report(value):
    lines = [
        "# IterPrep tracked image inventory",
        "",
        "Preparation only: no upload/untrack/removal.",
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check", action="store_true", help="Validate preparation inventory without writing"
    )
    args = parser.parse_args()
    try:
        value = build(REPO)
        serialized = json.dumps(value, ensure_ascii=False, indent=2) + "\n"
        if args.check:
            if (
                json.loads(DEFAULT_MANIFEST.read_text(encoding="utf-8")) != value
                or ignore_block(value) not in (REPO / ".gitignore").read_text(encoding="utf-8")
                or report(value) != (REPO / "docs/asset-inventory.md").read_text(encoding="utf-8")
            ):
                raise ValueError(
                    "Manifest, inventory report or ignore block differs from tracked files"
                )
        else:
            DEFAULT_MANIFEST.parent.mkdir(exist_ok=True)
            DEFAULT_MANIFEST.write_bytes(serialized.encode("utf-8"))
            (REPO / "docs/asset-inventory.md").write_bytes(report(value).encode("utf-8"))
            ignore = REPO / ".gitignore"
            text = ignore.read_text(encoding="utf-8")
            if BEGIN in text:
                start, end = text.index(BEGIN), text.index(END) + len(END)
                text = text[:start] + ignore_block(value) + text[end:]
            else:
                text = (
                    text.rstrip()
                    + "\n\n# Future restored images only; currently tracked files remain tracked.\n"
                    + ignore_block(value)
                    + "\n"
                )
            ignore.write_bytes(text.encode("utf-8"))
        print(
            f"Inventory PASS: {value['asset_count']} files, "
            f"{value['total_size_bytes']} bytes; images unchanged"
        )
    except Exception:
        print("Inventory validation FAILED (no images changed)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

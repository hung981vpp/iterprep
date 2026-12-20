# IterPrep R2-managed client images

The current Git tree contains no image files under mobile/ or admin_web/. The exact
50 images in [assets/manifest.json](../assets/manifest.json) are restored from public
Cloudflare R2 at their original paths before Flutter commands. They total 7,318,747
bytes (45 mobile, 5 admin_web; 48 PNG and 2 SVG; 39 unique contents, 50 immutable keys).
[The full inventory](asset-inventory.md) lists every path, size and SHA-256.

Bucket: iterprep-assets. Public base: https://assets.tracnghiem247.click.
iterprep-staging is private and is never used. No Cloudinary or runtime network-image
migration is involved: Flutter still bundles the restored files. The initial asset
migration kept UI, pubspec, launcher icons and splash definitions unchanged. No format conversion or compression
is performed by these tools. Old image blobs remain in Git history; it is not rewritten.

## Local development (Windows/Linux)

Python 3.12+; use python on PATH or the existing backend venv interpreter. From repo root:

```text
python scripts/assets/inventory.py --check
python scripts/assets/download.py
python scripts/assets/inventory.py --check --verify-local
```

On this Windows checkout the interpreter can be
`backend/.venv/Scripts/python.exe`. For Flutter use the existing portable environment
`E:\DATN\xcross\portable-env.ps1`; Android JDK/SDK configuration is documented in
[android-debug.md](android-debug.md). Restore assets BEFORE pub get, build_runner,
analyze, test or build in mobile/ and admin_web/.

Download needs no SDK, credentials, .env, backend runtime or cloud login. It uses only
public HTTPS, validates bounded size/SHA-256 in memory before any write, then installs
verified bytes atomically. Existing valid files are verified/skipped. Existing edits
are preserved with an error; --repair explicitly authorizes replacement after public
verification. Do not enable CDN image transformations that change the pinned bytes.

App-specific restore: `python scripts/assets/download.py --app mobile` or
`--app admin_web`. `--verify-public` reads every selected public URL without writing.
Admin also bundles the existing IterPrep logo shared with mobile. Add
`--include mobile/assets/branding/app-logo-v1.png` to an Admin-only restore;
the option accepts only existing manifest entries, preserves checksum validation,
and deduplicates paths. CI restores 5 Admin images plus that one shared logo;
the Mobile job still restores 45. The original 50-entry manifest and R2 objects
are unchanged; no second image blob, alias object or runtime image fetch is added.
No presigned URLs or Authorization headers are used. Non-200, redirects, encoded or
wrong-size/hash responses fail. Partial successful restores are resumable; failures
never install unverified bytes. Run tools from a trusted directory.

## Manifest and Git guard

The manifest is authoritative; inventory.py never reconstructs or rewrites it from
Git's empty image index. Default / --check validate its schema, generated inventory,
exact ignore block and Git boundaries without requiring local images. --verify-local
additionally requires every file and checks size/SHA. No network or credentials are
used by inventory.py.

All tracked image paths in mobile/ or admin_web/ are rejected, even if listed in the
manifest or staged with git add -f. Unknown untracked images are also rejected until
they follow the manifest workflow. The guard recognizes supported image extensions
plus common unsupported formats such as HEIC/JXL, case-insensitively. It is a source
control convention guard, not a detector of deliberately disguised binary payloads.

.gitignore has exact per-file paths, not broad image globs. Do not force-add images.
Fonts, pubspec, platform XML/JSON and source files stay tracked. .gitattributes keeps
the two restored SVGs byte-exact on Windows; download already writes binary bytes.
Use `git check-ignore <path>` to diagnose ignore rules.

## New or changed assets (separate operator-reviewed process)

1. Prepare the new original image locally. Existing content identities are immutable;
   changed bytes need a new SHA-256 and key, never an overwrite of an existing key.
2. Review a manifest entry with local_path, size_bytes, sha256, content_type and key
   `iterprep/assets/v1/sha256/<sha256>/<local_path>`, plus correct counts/totals.
   Update expected inventory-count tests intentionally when the bank changes.
3. An authorized operator uploads/verifies the proposed content before publishing a
   manifest referencing it. Normal development/CI must never upload.
4. Run `python scripts/assets/inventory.py --write-metadata` to refresh ONLY the report
   and managed ignore block from the reviewed manifest. This command never hashes new
   bytes into the manifest, changes an image or alters Git's index.
5. Verify all public URLs, local checksums and applicable Flutter checks/builds. Commit
   only the manifest, ignore/report/test/source updates. No image blobs or credentials.

A forced image add fails CI. Download mismatch is not permission to replace a manifest
checksum. Images outside the manifest cannot silently enter the new bank.

## CI: actual fresh-checkout restoration

The Windows/Linux asset-tools jobs validate the no-image Git tree and metadata, then
run `download.py --require-missing` BEFORE tests/dry-run. This mode preflights that
ALL selected image paths are absent before any fetch. It fails instead of deleting
existing files or accepting a local skip, and requires every selected image to be
downloaded. The post-restore inventory checks all SHA-256 values. Tests use synthetic
fake HTTP/S3 for error paths; the preceding CI step does real public HTTPS downloads.

Each Flutter job uses --app plus --require-missing immediately after checkout, before
Flutter setup/pub get/codegen/analyze/test. It therefore downloads 45 mobile or 6 admin
images from R2; no restored-image cache or secret is configured. The asset-tools jobs
download all 50. Outage or checksum failure blocks CI. Existing CD/publish workflows
and backend business code are unchanged.

## Local uploader (operator only; no upload in this removal step)

Dry-run is default: `python scripts/assets/upload.py --dry-run`. It validates all
local files without reading credentials, initializing boto3 or making cloud calls.
Explicit --apply alone can load three allowlisted values from ignored assets/.env;
existing environment variables take precedence per key, including empty values:

- R2_ASSETS_ENDPOINT=https://<32-lowercase-hex-account-id>.r2.cloudflarestorage.com
- R2_ASSETS_ACCESS_KEY_ID
- R2_ASSETS_SECRET_ACCESS_KEY

assets/.env.example contains placeholders. Copy only if assets/.env does not already
exist; never overwrite an existing file. Other variables/backend/.env are not loaded;
no process environment is changed. Literal KEY=value, optional export, quotes and
comments are supported, without interpolation or shell execution. Errors suppress
secrets. If all three environment keys exist, the file is not read. Download never
loads credential files. Use bucket-scoped object read/write credentials only.

Use the existing SDK pin for a separate local uploader environment if needed:
`python -m pip install boto3==1.44.22 --constraint backend/requirements-ai.lock`.
`python scripts/assets/upload.py --apply` is a separately authorized live action and
is blocked in CI. Conditional writes prevent overwrite; actual stored bytes and
metadata are read back. Retries verify existing immutable objects instead of replacing
them. No bucket creation/listing/deletion/policy change occurs. This PR performs no
upload/re-upload or other mutation on R2.

## Accepted migration evidence and remaining limits

PR #12 established public upload/verification and an independent clean-source build
at source commit 39de32515e3bcc4ac0e876db143017cf6dc482d1: 50 files restored without
credentials, 7,318,747 bytes, SHA-256 50/50. Mobile pub get/codegen/analyze passed,
66 mobile tests and 24 admin tests passed. Android release APK, Mobile Web and Admin
Web builds passed. APK Flutter images and Web images matched byte hashes (22 checks);
10 compiled launcher images matched decoded ARGB pixels exactly. Native splash color
and resource references were verified. 289 client source files were preserved after
text-only LF normalization. The removal step keeps the manifest/image bytes unchanged.

The Android build reported a MaterialIcons font-family warning. No UI/pubspec/font fix
is included here. Normal Android compilation optimizes native PNG representation;
this is separate from unchanged original/R2 bytes and passed pixel comparisons.
iOS native build/device cold launch, browser visual smoke and live OAuth/API integration
were not run for this migration. Catalog references and original iOS image bytes were
checked; those checks do not establish a successful iOS native build.

References:
- https://developers.cloudflare.com/r2/api/s3/api/
- https://developers.cloudflare.com/r2/buckets/public-buckets/

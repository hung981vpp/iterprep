# IterPrep public client assets — preparation only

Branch: feat/r2-assets. This phase provides tooling, a byte-exact manifest, dry-run and CI
preparation. It does not upload, delete/untrack/modify images, configure a bucket/domain,
merge a PR, change backend business/Supabase/VPS/CD, or use Cloudinary/private staging.

Follow-up: the operator reports that all 50 objects have been uploaded successfully.
This credential-loading change preserves the manifest and does not re-upload, modify or
independently verify those remote objects. Public verification and clean-restore acceptance
remain separate gates; no removal/untracking is performed.

## Inventory and immutable identity

[Full 50-file inventory](asset-inventory.md) and [manifest](../assets/manifest.json).

| Application | Image paths | Bytes |
|---|---:|---:|
| mobile | 45 | 7,277,694 |
| admin_web | 5 | 41,053 |
| Total | 50 | 7,318,747 (about 6.98 MiB) |

There are 48 PNG and 2 SVG files, with 39 unique byte sequences. Every local path gets its
own immutable object key, including duplicates: 50 paths/50 keys/50 public URLs. Nothing
is compressed, resized, converted or deduplicated. Fonts, README files and platform JSON/
XML remain in Git. Pubspec, UI, native launcher/splash and original asset paths are unchanged.
R2 is build-time source storage; the apps continue to bundle/use their existing local assets.

Manifest v1 fixes bucket=iterprep-assets and public_base_url=https://assets.tracnghiem247.click.
Each entry records local_path, object_key, size_bytes, full SHA-256 and content_type. Keys
have the form iterprep/assets/v1/sha256/<full-content-hash>/<original-local-path>. New content
requires a new key. No mutable latest path or signed URL is used. The private iterprep-staging
bucket is rejected by the validator and is never a target. Scripts expose no bucket override.
The two SVG paths use -text attributes to prevent Git newline conversion on Windows; existing
worktree/index bytes were verified identical. PNGs were already binary. No image bytes change.

## Local preparation and dry-run (no credentials/network/SDK)

Python 3.12+; use python on PATH or the existing backend venv interpreter. From repo root:

```text
python scripts/assets/inventory.py --check
python scripts/assets/upload.py --dry-run
python scripts/assets/download.py
python -m unittest discover -s scripts/assets/tests -v
```

The download command hashes valid local files and skips network access. In this preparation
checkout it should report verified_local=50, downloaded=0, verified_public=0. That result is
NOT proof that R2 or the public domain serves these objects. Upload defaults to dry-run even
without --dry-run; it validates all local bytes against the manifest before creating a client.
No R2 credentials, boto3, AWS profile/instance metadata or cloud requests are needed for dry-run.

inventory.py without --check explicitly regenerates only manifest, inventory report and the
exact-path ignore block from Git index bytes. It rejects modified/line-ending-altered image
worktrees and does not touch image contents or Git's index. Review regenerated metadata.
The preparation coverage test intentionally requires all 50 current images still tracked;
a future removal phase must explicitly update this guard after operator acceptance.

## Local upload (explicit operator action)

Supply ONLY these dedicated settings through the operator's environment or the local
`assets/.env` file; do not commit them, pass them as command flags or reuse a private-source bucket:

- R2_ASSETS_ENDPOINT: https://<32-lowercase-hex-account-id>.r2.cloudflarestorage.com.
- R2_ASSETS_ACCESS_KEY_ID.
- R2_ASSETS_SECRET_ACCESS_KEY.

Use an R2 token scoped to object read/write for iterprep-assets only, with no access to
iterprep-staging or bucket/account administration. This tooling creates no credentials.
Credentials are read only with explicit --apply; errors do not print SDK details/keys.
Copy `assets/.env.example` to `assets/.env` only if it does not already exist, and replace
its placeholders locally. Never overwrite an existing credential file. `assets/.env` is
Git ignored; the example contains placeholders only. The uploader resolves this path from
the repository root (`--root` when supplied), independently of the current working directory.
For each of the three keys above, an existing environment variable takes precedence,
including an empty value (which fails credential validation rather than falling back).
If all three variables exist, no file is opened. Other keys are ignored; `backend/.env` is
never loaded. No process environment is modified. The file supports literal KEY=value,
optional `export`, single/double quotes and comments; no variable interpolation, shell
execution, escape processing or multiline values. Invalid/duplicate selected entries fail
with sanitized errors. UTF-8 with or without BOM and Windows/Linux newlines are supported.
Dry-run and download never invoke this loader or read credential files.
No bucket creation, ACL/public-domain/policy change, listing, deletion or overwrite occurs.

For a fresh local upload venv (optional), install the same SDK pin/constraints as the repo:

```text
python -m pip install boto3==1.44.22 --constraint backend/requirements-ai.lock
```

The existing backend venv already supplies this dependency; no app dependencies are changed.
Operator commands after separate authorization:

```text
python scripts/assets/upload.py --dry-run
python scripts/assets/upload.py --apply
```

Windows with the existing repo venv:

```powershell
.\backend\.venv\Scripts\python.exe scripts/assets/upload.py --dry-run
# LIVE UPLOAD, only when the operator authorizes it and env credentials are supplied:
.\backend\.venv\Scripts\python.exe scripts/assets/upload.py --apply
```

--apply is blocked in CI. Conditional PutObject If-None-Match:* prevents replacement of an
existing key. Content-MD5 protects transport; full SHA-256 is the content identity. The uploader
sets the original Content-Type and public max-age=31536000, immutable; no Content-Encoding or
image transformation is applied. It then GETs/checks actual stored bytes and metadata. A 412
is accepted only if the existing object's bytes/type/SHA match. Conflicts abort, never overwrite.
Uploads are resumable per file; partial failure can leave valid immutable objects. Re-running
the same manifest verifies/skips identical objects. It does not delete a failed batch.

## Public restore and verification (Windows/Linux; no credentials)

```text
python scripts/assets/download.py --app mobile
python scripts/assets/download.py --app admin_web
python scripts/assets/download.py --verify-public
```

Default: validate size/SHA of local files, skip valid ones, fetch missing ones. Local mismatches
are preserved and fail; --repair explicitly permits replacement after remote verification.
--verify-public fetches every selected URL and verifies bytes without writing any asset. Use it
without --app for the required full 50-object acceptance. Non-200/redirect/encoded/wrong-length/
wrong-hash responses fail. No R2 SDK, access token, Authorization header or presigned URL is used.

Remote data is size-bounded and SHA-verified in memory BEFORE any image bytes are written.
A verified file is installed atomically in its original path. Symlinks, traversal, reserved
Windows paths, unsupported types and duplicate/case-colliding paths are rejected. Each file is
atomic; a failed batch preserves existing files and any earlier verified restores. Run from a
trusted checkout, not a directory writable by an untrusted concurrent process. Do not enable
CDN image transforms that change bytes; a checksum failure must not be bypassed or auto-rehashed.

## CI preparation

Checks restores/verifies the relevant app assets before Flutter setup/pub get/codegen/test.
Current images remain tracked, so this stage makes no R2/public requests and needs no secrets.
The asset-tools matrix runs on Windows/Linux: manifest/ignore/Git-byte checks, synthetic HTTP/
SDK/filesystem tests, upload dry-run and verified-local restore. Existing CD/publish workflows
are unchanged. This does not run a live upload or pretend synthetic tests prove public access.

The root .gitignore lists precisely the 50 manifest paths. Ignore rules do not untrack current
files. After an approved future removal, restored files will be ignored instead of re-added.
New images require manifest/inventory/ignore review; broad wildcards do not silently hide them.
No history rewrite or removal is part of this task. Future untracking also leaves old Git
history intact; changing that history is not implicitly authorized.

## Required acceptance before any later untracking

1. Operator authorizes --apply with bucket-scoped local credentials; all 50 objects are
   uploaded or already present with verified matching bytes. Preserve the original inventory.
2. Run download.py --verify-public for ALL 50 URLs; report count, bytes and all SHA checks.
   A local skip, S3 read-back or a bucket root response is not sufficient public verification.
3. Rehearse a clean source snapshot with no image files, then restore from the public URL,
   check all 50 original paths/hashes and run both applications' existing Flutter checks/builds.
   Keep icons/splash/pubspec/UI and their bytes unchanged. No credentials are required.
4. Record evidence and request explicit approval for a separate removal PR. This preparation
   contains no untrack command or automation; do not remove anything just because CI is green.

For the clean-snapshot rehearsal AFTER upload/public verification, an operator can save/run
this Python snippet locally. It exports only tracked source and omits images into a fresh
separate directory, without deleting or altering the current checkout. It is NOT run here:

```python
import io, json, subprocess, sys, tarfile, tempfile
from pathlib import Path

repo = Path.cwd()
manifest = json.loads((repo / "assets/manifest.json").read_text(encoding="utf-8"))
images = {item["local_path"] for item in manifest["files"]}
target = Path(tempfile.mkdtemp(prefix="iterprep-clean-assets-"))
archive_bytes = subprocess.check_output(["git", "archive", "HEAD"], cwd=repo)
with tarfile.open(fileobj=io.BytesIO(archive_bytes)) as archive:
    members = [member for member in archive.getmembers() if member.name not in images]
    archive.extractall(target, members=members, filter="data")
assert all(not (target / path).exists() for path in images)
subprocess.run([sys.executable, str(target / "scripts/assets/download.py")], cwd=target, check=True)
print("Clean restored snapshot:", target)
```

Then, with the documented Flutter toolchain on PATH (portable environment on Windows), run
pub get --enforce-lockfile, build_runner, analyze, tests and the target builds in both app
folders, using the same commands as CI. The exported snapshot has no .git; it is an isolated
missing-assets rehearsal, not a claim of a completed Git removal/merge. Preserve its outputs
until review. The clean restore/public 50-object check remains NOT_RUN by this tooling task; the
operator-reported upload was not repeated or independently verified in this follow-up.

References:
- https://developers.cloudflare.com/r2/api/s3/api/
- https://developers.cloudflare.com/r2/buckets/public-buckets/

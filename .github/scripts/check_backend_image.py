"""Verify the exact Docker image before registry login; no secrets or services needed."""

import json
import subprocess
import sys
import time
import uuid

# This runs inside the image; only fixed validation outcomes are returned to CI.
IMAGE_CHECK = r"""
from importlib.metadata import PackageNotFoundError, version
from pathlib import Path

root = Path('/app')
assert (root / 'app/core/certs/supabase-prod-ca-2021.crt').is_file(), 'Missing runtime CA'
for name in ('mobile', 'admin_web', 'tests', '.git', '.venv'):
    assert not (root / name).exists(), 'Unexpected build input in image'
for path in root.rglob('*'):
    assert not (path.name == '.env' or path.name.startswith('.env.')), 'Environment file in image'
    sensitive_name = path.name == 'credentials' or path.name.startswith('credentials.')
    assert not sensitive_name, 'Credential file in image'
    key_suffixes = ('.key', '.pem', '.p12', '.pfx')
    assert path.suffix.lower() not in key_suffixes, 'Private key material in image'
checked = 0
for line in (root / 'requirements-ai.lock').read_text().splitlines():
    if not line.strip() or line.startswith('#'):
        continue
    name, expected = line.strip().split('==')
    try:
        actual = version(name)
    except PackageNotFoundError:
        continue  # A constraints file does not require every listed package to be installed.
    assert actual == expected, 'Installed SDK dependency violates constraints'
    checked += 1
assert checked > 0, 'No constrained dependencies were checked'
print('Image contents, runtime CA and SDK constraints: PASS')
"""
HEALTH_CHECK = """
import json, urllib.request
with urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=2) as response:
    assert response.status == 200
    body = json.load(response)
    assert body['status'] == 'ok' and body['service'] == 'iterprep-api'
    assert isinstance(body['version'], str) and body['version']
"""


def docker(*args: str, input_text: str | None = None) -> str:
    result = subprocess.run(
        ["docker", *args],
        input=input_text,
        check=False,
        capture_output=True,
        text=True,
        timeout=90,
    )
    if result.returncode:
        raise RuntimeError("Docker verification command failed; output suppressed")
    return result.stdout


def main(image: str) -> None:
    config = json.loads(docker("image", "inspect", image))[0]["Config"]
    if config.get("User") not in ("appuser", "1000", "1000:1000"):
        raise RuntimeError("Image must run as the non-root app user")
    forbidden = (
        "DATABASE_URL",
        "SUPABASE_",
        "OPENAI_",
        "R2_",
        "LEARNING_DATABASE_URL",
        "CONTENT_DATABASE_URL",
        "ASSESSMENT_DATABASE_URL",
        "AGENTS_DATABASE_URL",
        "RAG_DATABASE_URL",
        "MAINTENANCE_DATABASE_URL",
    )
    if any(item.split("=", 1)[0].startswith(forbidden) for item in config.get("Env", [])):
        raise RuntimeError("Runtime credentials/config must not be baked into the image")
    name = "iterprep-smoke-" + uuid.uuid4().hex[:12]
    try:
        docker(
            "run",
            "--detach",
            "--name",
            name,
            "--network",
            "none",
            "--read-only",
            "--tmpfs",
            "/tmp:rw,noexec,nosuid,size=64m",
            "--cap-drop",
            "ALL",
            "--security-opt",
            "no-new-privileges",
            image,
        )
        deadline = time.monotonic() + 60
        while True:
            try:
                docker("exec", name, "python", "-c", HEALTH_CHECK)
                break
            except RuntimeError:
                if time.monotonic() >= deadline:
                    raise RuntimeError("Container did not reach HTTP 200 /health in 60s") from None
                time.sleep(2)
        docker("exec", name, "python", "-m", "pip", "check")
        docker("exec", "-i", name, "python", "-", input_text=IMAGE_CHECK)
        print("Container non-root startup, HTTP 200 /health, pip check and image contents: PASS")
    finally:
        subprocess.run(["docker", "rm", "-f", name], capture_output=True, timeout=20, check=False)


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2:
            raise ValueError("Exactly one image tag is required")
        main(sys.argv[1])
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Image verification FAILED: {error}", file=sys.stderr)
        raise SystemExit(1) from None

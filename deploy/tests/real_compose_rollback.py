"""SYNTHETIC CI only: real Compose replacement/rollback, synthetic registry/DB fault."""

import importlib.util
import json
import subprocess
import tempfile
import uuid
from pathlib import Path

SPEC = importlib.util.spec_from_file_location(
    "runtime_deploy", Path(__file__).resolve().parents[1] / "runtime/deploy.py"
)
deploy = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(deploy)


def command(*args, cwd):
    result = subprocess.run(args, cwd=cwd, text=True, capture_output=True, timeout=120, check=False)
    if result.returncode:
        raise RuntimeError("Synthetic Compose harness failed; output suppressed")
    return result.stdout


class LocalRegistryFixture:
    """Map two private-shaped references to local fixture tags, never contact GHCR.

    Production digest validation and transport binding have separate unit tests.
    Compose/containers/HTTP/exec/rollback here use the actual local Docker daemon.
    """

    def __init__(self, root, aliases):
        self.root, self.aliases = root, aliases
        self.transitions = []

    def __call__(self, arguments, **kwargs):
        if arguments[0] == "pull":
            if arguments[1] not in self.aliases:
                raise AssertionError("Only synthetic aliases may be pulled in this harness")
            deploy.docker(["image", "inspect", self.aliases[arguments[1]]], **kwargs)
            return "SYNTHETIC registry: cached fixture verified"
        if arguments[:2] == ["image", "inspect"]:
            alias = arguments[2]
            if alias not in self.aliases:
                raise AssertionError("Unexpected image in synthetic registry")
            values = json.loads(deploy.docker(["image", "inspect", self.aliases[alias]], **kwargs))
            values[0]["RepoDigests"] = [alias]
            return json.dumps(values)
        if arguments[0] == "compose" and "up" in arguments:
            config_args = arguments[: arguments.index("up")] + ["config", "--format", "json"]
            config = json.loads(deploy.docker(config_args, **kwargs))
            alias = config["services"]["iterprep-api"]["image"]
            local = self.aliases[alias]
            transport = self.root / "synthetic-transport.json"
            transport.write_text(json.dumps({"services": {"iterprep-api": {"image": local}}}))
            index = arguments.index("up")
            arguments = arguments[:index] + ["-f", str(transport)] + arguments[index:]
            self.transitions.append(alias)
        return deploy.docker(arguments, **kwargs)


def main():
    identity = uuid.uuid4().hex[:12]
    project = "iterprep-ci-rollback-" + identity
    old_tag, new_tag = (
        "iterprep-ci-rollback:" + identity + "-old",
        "iterprep-ci-rollback:" + identity + "-new",
    )
    old, new = [deploy.REPOSITORY + "@sha256:" + value * 64 for value in ("1", "2")]
    assert project.startswith("iterprep-ci-rollback-") and len(identity) == 12
    with tempfile.TemporaryDirectory(prefix="iterprep-ci-rollback-") as directory:
        root = Path(directory)
        (root / "server.py").write_text(
            "import http.server,json\n"
            "class Handler(http.server.BaseHTTPRequestHandler):\n"
            " def do_GET(self):\n"
            "  self.send_response(200); self.end_headers(); "
            "self.wfile.write(json.dumps(dict(status='ok',service='iterprep-api',"
            "version='SYNTHETIC-CI')).encode())\n"
            " def log_message(self,*args): pass\n"
            "http.server.HTTPServer(('0.0.0.0',8000),Handler).serve_forever()\n"
        )
        (root / "Dockerfile").write_text(
            "FROM python:3.13-slim\nWORKDIR /app\nCOPY server.py .\n"
            'USER 1000:1000\nCMD ["python","server.py"]\n'
        )
        base = root / "compose.yaml"
        base.write_text(
            json.dumps(
                {
                    "name": project,
                    "services": {
                        "iterprep-api": {
                            "image": old,
                            "network_mode": "none",
                            "read_only": True,
                            "cap_drop": ["ALL"],
                            "security_opt": ["no-new-privileges"],
                            "healthcheck": {
                                "test": ["CMD", "python", "-c", deploy.HEALTH],
                                "interval": "1s",
                                "timeout": "5s",
                                "retries": 20,
                            },
                        }
                    },
                }
            )
        )
        original = base.read_bytes()
        fixture = LocalRegistryFixture(root, {old: old_tag, new: new_tag})
        instance = deploy.Deployment(root, base.name, project=project, timeout=60, runner=fixture)
        # Test-only deterministic post-switch failure; never included in production tooling.
        instance.probe = (
            "import os,sys; sys.exit(1 if os.environ.get('ITERPREP_SYNTHETIC_CANDIDATE') else 0)"
        )
        try:
            command("docker", "build", "--tag", old_tag, ".", cwd=root)
            (root / "Dockerfile").write_text(
                "FROM " + old_tag + "\nENV ITERPREP_SYNTHETIC_CANDIDATE=1\n"
            )
            command("docker", "build", "--tag", new_tag, ".", cwd=root)
            instance.up()  # Bootstrap this isolated fixture project only.
            initial, before = instance.container()
            result = instance.run(
                new, release={"sequence": 20, "source_sha": "a" * 40, "image": new}
            )
            current, after = instance.container()
            if (
                result != 3
                or initial == current
                or before["Image"] != after["Image"]
                or (root / "compose.override.yaml").exists()
                or base.read_bytes() != original
                or fixture.transitions != [old, new, old]
            ):
                raise AssertionError(
                    "Real container/image/config rollback did not match the baseline"
                )
            instance.verify(before["Image"])
            print("SYNTHETIC real Compose automatic rollback after replacement: PASS")
        finally:
            # Scope cleanup to this generated project and two local fixture tags only.
            command(
                "docker",
                "compose",
                "--project-name",
                project,
                "-f",
                str(base),
                "down",
                "--timeout",
                "5",
                cwd=root,
            )
            subprocess.run(
                ["docker", "image", "rm", old_tag, new_tag],
                cwd=root,
                capture_output=True,
                timeout=30,
                check=False,
            )


if __name__ == "__main__":
    main()

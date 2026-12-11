"""Manual digest deployment on Linux; never invoked automatically by CI."""

import argparse
import base64
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime
from functools import wraps
from pathlib import Path

REPOSITORY = "ghcr.io/hung981vpp/iterprep-api-private"
DIGEST = re.compile(r"sha256:[0-9a-f]{64}\Z")
CURRENT_IMAGE = re.compile(re.escape(REPOSITORY) + r"(?:@sha256:[0-9a-f]{64}|:sha-[0-9a-f]{40})\Z")
HEALTH = """
import json, urllib.request
with urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3) as response:
    assert response.status == 200
    value = json.load(response)
    assert value['status'] == 'ok' and value['service'] == 'iterprep-api'
    assert isinstance(value['version'], str) and value['version']
"""


def safe_print(*args, **kwargs):
    try:
        print(*args, **kwargs)
    except OSError:
        pass  # Losing SSH/log transport must not break a verified deployment or rollback.


def log_stage(name: str, status: str) -> None:
    # No arbitrary fields/exception messages: Docker/config/driver output may contain secrets.
    event = {"time": datetime.now(UTC).isoformat(), "stage": name, "status": status}
    try:
        safe_print(json.dumps(event, sort_keys=True), flush=True)
    except OSError:
        pass  # A disconnected log consumer must not prevent rollback.


@contextmanager
def stage(name: str):
    log_stage(name, "start")
    try:
        yield
    except BaseException:
        log_stage(name, "fail")
        raise
    else:
        log_stage(name, "pass")


def staged(name: str):
    def decorate(function):
        @wraps(function)
        def invoke(*args, **kwargs):
            with stage(name):
                return function(*args, **kwargs)

        return invoke

    return decorate


class DeploymentError(Exception):
    pass


class Busy(DeploymentError):
    pass


def image_reference(value: str) -> str:
    digest = value.removeprefix(REPOSITORY + "@")
    if not DIGEST.fullmatch(digest):
        raise DeploymentError(
            "Supply a sha256 digest from iterprep-api-private, not a tag/public image"
        )
    return REPOSITORY + "@" + digest


def atomic_write(path: Path, data: bytes) -> None:
    if path.is_symlink():
        raise DeploymentError("Refusing a symlink for managed deployment state")
    fd, temporary = tempfile.mkstemp(prefix=".deploy-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
        fsync_directory(path.parent)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def fsync_directory(path: Path) -> None:
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


class DeploymentLock:
    def __init__(self, path: Path):
        self.path = path
        self.fd = None

    def __enter__(self):
        import fcntl

        self.fd = os.open(self.path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
        try:
            fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            log_stage("lock", "busy")
            os.close(self.fd)
            self.fd = None
            raise Busy("Another deployment holds the runtime lock") from None
        return self

    def __exit__(self, *_):
        if self.fd is not None:
            os.close(self.fd)  # Close-on-exec prevents child processes retaining this lock.


def docker(
    arguments: list[str], *, cwd: Path, input_text: str | None = None, timeout: int = 120
) -> str:
    env = {k: v for k, v in os.environ.items() if not k.startswith("COMPOSE_")}
    env["COMPOSE_DISABLE_ENV_FILE"] = "1"
    try:
        result = subprocess.run(
            ["docker", *arguments],
            cwd=cwd,
            env=env,
            input=input_text,
            text=True,
            capture_output=True,
            timeout=timeout,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        raise DeploymentError("Docker unavailable or timed out; output suppressed") from None
    if result.returncode:
        raise DeploymentError("Docker command failed; output suppressed")
    return result.stdout


class Deployment:
    def __init__(
        self,
        root: Path,
        compose_file: str,
        service: str = "iterprep-api",
        project: str | None = None,
        timeout: int = 120,
        runner=docker,
    ):
        self.root = root.expanduser().resolve(strict=True)
        self.base = self.root / compose_file
        if (
            self.base.is_symlink()
            or self.base.resolve().parent != self.root
            or not self.base.is_file()
        ):
            raise DeploymentError(
                "Compose file must be a regular file directly in the runtime directory"
            )
        if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", service):
            raise DeploymentError("Invalid service name")
        if project and not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", project):
            raise DeploymentError("Invalid project name")
        if not 10 <= timeout <= 600:
            raise DeploymentError("Check timeout must be between 10 and 600 seconds")
        self.service, self.project, self.timeout, self.runner = service, project, timeout, runner
        self.override = self.root / "compose.override.yaml"
        for alternate in (
            "compose.override.yml",
            "docker-compose.override.yml",
            "docker-compose.override.yaml",
        ):
            if (self.root / alternate).exists():
                raise DeploymentError(
                    "Competing Compose override found; review runtime configuration first"
                )
        self.state = self.root / ".deploy-state"
        if self.state.is_symlink():
            raise DeploymentError("Refusing a symlink state directory")
        self.state.mkdir(mode=0o700, exist_ok=True)
        self.pending = self.state / "pending.json"
        self.watermark = self.state / "cd-watermark.json"
        self.release = None
        self.probe = Path(__file__).with_name("check_modules.py").read_text(encoding="utf-8")

    def call(self, *arguments: str, input_text: str | None = None, timeout: int | None = None):
        return self.runner(
            list(arguments), cwd=self.root, input_text=input_text, timeout=timeout or self.timeout
        )

    def compose(self, *arguments: str):
        command = ["compose", "--project-directory", str(self.root)]
        if self.project:
            command += ["--project-name", self.project]
        command += [
            "--env-file",
            str(self.root / ".env") if (self.root / ".env").is_file() else "/dev/null",
            "-f",
            str(self.base),
        ]
        if self.override.exists():
            command += ["-f", str(self.override)]
        return self.call(*command, *arguments)

    def config(self):
        value = json.loads(self.compose("config", "--format", "json"))
        self.project = value["name"]
        service = value["services"][self.service]
        if service.get("build") or not CURRENT_IMAGE.fullmatch(service.get("image", "")):
            raise DeploymentError(
                "Existing service must use the private GHCR digest/SHA image without build"
            )
        return service

    def container(self):
        ids = self.compose("ps", "--all", "--quiet", self.service).split()
        if len(ids) != 1:
            raise DeploymentError("Exactly one existing service container is required")
        value = json.loads(self.call("container", "inspect", ids[0]))[0]
        labels = value["Config"]["Labels"]
        if (
            labels.get("com.docker.compose.project") != self.project
            or labels.get("com.docker.compose.service") != self.service
            or labels.get("com.docker.compose.project.working_dir") != str(self.root)
        ):
            raise DeploymentError("Container belongs to a different Compose stack")
        return ids[0], value

    @staged("container_verify")
    def verify(self, expected_id: str):
        cid, value = self.container()
        state = value["State"]
        if (
            value["Image"] != expected_id
            or not state["Running"]
            or state.get("Health", {}).get("Status") != "healthy"
        ):
            raise DeploymentError("Container image/state/health does not match the deployment")
        with stage("http_health"):
            self.call("exec", cid, "python", "-c", HEALTH)
        with stage("database_modules"):
            self.call("exec", "-i", cid, "python", "-", input_text=self.probe)

    @staged("container_replace")
    def up(self):
        self.compose(
            "up",
            "--detach",
            "--no-deps",
            "--no-build",
            "--pull",
            "never",
            "--force-recreate",
            "--wait",
            "--wait-timeout",
            str(self.timeout),
            self.service,
        )

    def save(self, path: Path, value: dict):
        atomic_write(path, (json.dumps(value, indent=2, sort_keys=True) + "\n").encode())

    @staged("rollback")
    def restore(self, record: dict):
        # Restore persistent image configuration BEFORE recreating the old container.
        if record["override_before"] is None:
            if self.override.exists():
                self.override.unlink()
                fsync_directory(self.root)
        else:
            atomic_write(self.override, base64.b64decode(record["override_before"], validate=True))
        if hashlib.sha256(self.base.read_bytes()).hexdigest() != record["compose_sha256"]:
            raise DeploymentError("Base Compose changed; manual recovery required")
        self.project = record["project"]
        old = self.config()
        if old["image"] != record["previous_image"]:
            raise DeploymentError("Restored effective image does not match previous configuration")
        cached = json.loads(self.call("image", "inspect", old["image"]))[0]
        if cached["Id"] != record["previous_id"]:
            raise DeploymentError(
                "Previous local image changed or is missing; do not prune rollback images"
            )
        self.up()
        self.verify(record["previous_id"])

    def finish(self, record: dict, outcome: str):
        completed = {**record, "outcome": outcome, "finished_at": datetime.now(UTC).isoformat()}
        self.save(self.state / (record["deployment_id"] + ".json"), completed)
        if record.get("release"):
            current = self.read_watermark()
            if (
                current
                and {k: current[k] for k in ("sequence", "source_sha", "image")}
                == record["release"]
            ):
                self.save(self.watermark, {**record["release"], "status": outcome})
        self.pending.unlink()
        fsync_directory(self.state)

    def read_watermark(self):
        if self.watermark.is_symlink():
            raise DeploymentError("Refusing a symlink CD watermark")
        if not self.watermark.exists():
            return None
        value = json.loads(self.watermark.read_bytes())
        if set(value) != {"sequence", "source_sha", "image", "status"}:
            raise DeploymentError("Invalid CD watermark; operator recovery required")
        self.validate_release(
            {k: value[k] for k in ("sequence", "source_sha", "image")}, value["image"]
        )
        if value["status"] not in (
            "ACCEPTED",
            "SUCCEEDED",
            "ROLLED_BACK",
            "RECOVERED_AFTER_INTERRUPTION",
        ):
            raise DeploymentError("Invalid CD watermark status")
        return value

    @staticmethod
    def validate_release(value: dict, target: str):
        if (
            set(value) != {"sequence", "source_sha", "image"}
            or type(value["sequence"]) is not int
            or not 0 < value["sequence"] < 2**53
            or not re.fullmatch(r"[0-9a-f]{40}", value["source_sha"])
            or value["image"] != target
            or image_reference(target) != target
        ):
            raise DeploymentError("Invalid immutable CD release identity")

    def accept_release(self, value: dict, target: str) -> bool:
        self.validate_release(value, target)
        current = self.read_watermark()
        if current:
            if value["sequence"] < current["sequence"]:
                raise DeploymentError("Stale CD release is blocked")
            if value["sequence"] == current["sequence"]:
                if {k: current[k] for k in value} != value:
                    raise DeploymentError("Conflicting CD release replay is blocked")
                if current["status"] == "SUCCEEDED":
                    return True
        self.release = dict(value)
        # Highest accepted sequence is durable even if rollout later fails and rolls back.
        self.save(self.watermark, {**value, "status": "ACCEPTED"})
        return False

    def validate_record(self, record: dict):
        if (
            record.get("version") != 1
            or record.get("compose_file") != self.base.name
            or record.get("service") != self.service
            or not re.fullmatch(r"[0-9a-f]{32}", record.get("deployment_id", ""))
            or not CURRENT_IMAGE.fullmatch(record.get("previous_image", ""))
            or not DIGEST.fullmatch(record.get("previous_id", ""))
        ):
            raise DeploymentError(
                "Invalid interrupted-deployment journal; manual recovery required"
            )
        if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", record.get("project", "")):
            raise DeploymentError("Invalid recorded project")
        if self.project and self.project != record.get("project"):
            raise DeploymentError("Interrupted deployment belongs to another Compose project")
        if record["override_before"] is not None:
            self.check_override(base64.b64decode(record["override_before"], validate=True))

    def check_override(self, data: bytes):
        value = json.loads(data)
        expected = {"services": {self.service: {"image": value["services"][self.service]["image"]}}}
        if value != expected or not CURRENT_IMAGE.fullmatch(
            expected["services"][self.service]["image"]
        ):
            raise DeploymentError("Managed override must contain only this service's private image")

    def run(
        self, target: str | None, recover_only: bool = False, release: dict | None = None
    ) -> int:
        if target is not None:
            target = image_reference(target)  # Reject tags/public refs before any Docker command.
        self.release = None
        log_stage("lock", "start")
        with DeploymentLock(self.state / "deployment.lock"):
            log_stage("lock", "pass")
            replay = False
            if release is not None:
                with stage("release_order"):
                    replay = self.accept_release(release, target)
            host = os.getenv("DOCKER_HOST", "unix:///var/run/docker.sock")
            context = json.loads(self.call("context", "inspect"))[0]
            if not host.startswith("unix://") or not context["Endpoints"]["docker"][
                "Host"
            ].startswith("unix://"):
                raise DeploymentError("Only a local Unix Docker daemon is supported")
            if self.override.is_symlink() or self.pending.is_symlink():
                raise DeploymentError("Refusing symlink deployment files")
            if self.pending.exists():
                record = json.loads(self.pending.read_bytes())
                self.validate_record(record)
                try:
                    self.restore(record)
                    self.finish(record, "RECOVERED_AFTER_INTERRUPTION")
                    safe_print(
                        "Interrupted deployment rolled back; re-run explicitly for a new deployment"
                    )
                    return 3
                except (Exception, KeyboardInterrupt):
                    safe_print(
                        "ROLLBACK FAILED: inspect protected state/history; "
                        "manual recovery required",
                        file=sys.stderr,
                    )
                    log_stage("deployment", "rollback_failed")
                    return 4
            if replay:
                with stage("replay_verify"):
                    if self.config()["image"] != target:
                        raise DeploymentError(
                            "Successful CD release no longer active; operator review required"
                        )
                    cached = json.loads(self.call("image", "inspect", target))[0]
                    self.verify(cached["Id"])
                return 0
            if recover_only:
                safe_print("No interrupted deployment to recover")
                return 0
            if target is None:
                raise DeploymentError("An image digest is required")
            before = self.override.read_bytes() if self.override.exists() else None
            if before is not None:
                self.check_override(before)
            compose_hash = hashlib.sha256(self.base.read_bytes()).hexdigest()
            current = self.config()
            if release is not None and (
                current.get("privileged")
                or current.get("volumes")
                or current.get("devices")
                or current.get("cap_add")
                or current.get("pid") == "host"
                or current.get("network_mode") == "host"
                or current.get("user") not in (None, "appuser", "1000", "1000:1000")
            ):
                raise DeploymentError("CI deployment requires an isolated non-root API service")
            _, old_container = self.container()
            old_image = json.loads(self.call("image", "inspect", current["image"]))[0]
            if old_image["Id"] != old_container["Image"]:
                raise DeploymentError(
                    "Running image differs from Compose; reconcile it before deployment"
                )
            self.verify(
                old_image["Id"]
            )  # Establish a viable rollback baseline before pulling/replacing.
            with stage("pull_image"):
                self.call("pull", target, timeout=600)
            candidate = json.loads(self.call("image", "inspect", target))[0]
            if (
                target not in candidate.get("RepoDigests", [])
                or candidate.get("Os") != "linux"
                or candidate.get("Architecture") != old_image.get("Architecture")
            ):
                raise DeploymentError("Pulled image digest/platform verification failed")
            if (
                hashlib.sha256(self.base.read_bytes()).hexdigest() != compose_hash
                or self.config() != current
            ):
                raise DeploymentError("Runtime configuration changed while preparing deployment")
            if release is not None and candidate.get("Config", {}).get("User") not in (
                "appuser",
                "1000",
                "1000:1000",
            ):
                raise DeploymentError("CI image must retain the reviewed non-root app user")
            record = {
                "version": 1,
                "compose_file": self.base.name,
                "deployment_id": uuid.uuid4().hex,
                "started_at": datetime.now(UTC).isoformat(),
                "project": self.project,
                "service": self.service,
                "previous_image": current["image"],
                "previous_id": old_image["Id"],
                "release": self.release,
                "candidate_image": target,
                "candidate_id": candidate["Id"],
                "compose_sha256": compose_hash,
                "override_before": base64.b64encode(before).decode()
                if before is not None
                else None,
            }
            with stage("snapshot"):
                self.save(self.pending, record)  # Durable before configuration/container changes.
            try:
                override = {"services": {self.service: {"image": target}}}
                with stage("image_config"):
                    self.save(self.override, override)
                if self.config()["image"] != target:
                    raise DeploymentError("Compose did not resolve the requested image")
                self.up()
                self.verify(candidate["Id"])
                with stage("commit"):
                    self.finish(record, "SUCCEEDED")
                safe_print(
                    "Deployment SUCCEEDED: digest, container health and "
                    "three read-only module checks PASS"
                )
                log_stage("deployment", "succeeded")
                return 0
            except (Exception, KeyboardInterrupt):
                # Covers partial Compose failures, timeouts, signals and post-switch failures.
                try:
                    self.restore(record)
                    self.finish(record, "ROLLED_BACK")
                    log_stage("deployment", "rolled_back")
                    safe_print(
                        "Deployment FAILED; previous image config/container restored and verified",
                        file=sys.stderr,
                    )
                    return 3
                except (Exception, KeyboardInterrupt):
                    safe_print(
                        "ROLLBACK FAILED: image config restored where possible; "
                        "inspect state/history",
                        file=sys.stderr,
                    )
                    log_stage("deployment", "rollback_failed")
                    return 4


def interrupted(_signal, _frame):
    raise KeyboardInterrupt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("digest", nargs="?")
    parser.add_argument("--runtime-dir", type=Path, default=Path.home() / "apps/iterprep-runtime")
    parser.add_argument(
        "--compose-file", help="Auto-detect exactly one standard Compose file if omitted"
    )
    parser.add_argument("--service", default="iterprep-api")
    parser.add_argument("--project-name")
    parser.add_argument("--check-timeout", type=int, default=120)
    parser.add_argument("--recover", action="store_true")
    args = parser.parse_args()
    if sys.platform != "linux":
        parser.error("Deployment requires Linux/POSIX; tests can use a fake Docker runner")
    signal.signal(signal.SIGTERM, interrupted)
    try:
        if args.compose_file is None:
            candidates = [
                name
                for name in (
                    "compose.yaml",
                    "compose.yml",
                    "docker-compose.yaml",
                    "docker-compose.yml",
                )
                if (args.runtime_dir.expanduser() / name).is_file()
            ]
            if len(candidates) != 1:
                raise DeploymentError(
                    "Pass --compose-file; runtime must have one unambiguous Compose file"
                )
            args.compose_file = candidates[0]
        return Deployment(
            args.runtime_dir, args.compose_file, args.service, args.project_name, args.check_timeout
        ).run(args.digest, args.recover)
    except Busy:
        safe_print("Deployment blocked: another deployment is running", file=sys.stderr)
        return 75
    except (Exception, KeyboardInterrupt):
        safe_print(
            "Deployment stopped; inspect protected state/history; details suppressed",
            file=sys.stderr,
        )
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/python3 -I
"""Install as /usr/local/sbin/iterprep-deploy; sudoers permits NO arguments."""

import json
import os
import re
import signal
import stat
import sys
import types
from pathlib import Path

CONFIG = Path("/etc/iterprep/deployment.json")
TOOL = Path("/opt/iterprep-deploy/runtime/deploy.py")


def protected(path):
    value = path.lstat()
    if stat.S_ISLNK(value.st_mode) or value.st_uid != 0 or value.st_mode & 0o022:
        raise ValueError("Deployment code/config must be root-owned and not writable by CI")


def release(value):
    if (
        set(value) != {"sequence", "source_sha", "image"}
        or type(value["sequence"]) is not int
        or not 0 < value["sequence"] < 2**53
        or not re.fullmatch(r"[0-9a-f]{40}", value["source_sha"])
        or not re.fullmatch(
            r"ghcr\.io/hung981vpp/iterprep-api-private@sha256:[0-9a-f]{64}", value["image"]
        )
    ):
        raise ValueError("Invalid release request")
    return value


def configuration(value):
    if (
        set(value) != {"enabled", "runtime_dir", "compose_file", "project", "service"}
        or value["enabled"] is not True
        or value["project"] != "iterprep"
        or value["service"] != "iterprep-api"
        or value["compose_file"]
        not in ("compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml")
    ):
        raise ValueError("Server CD disabled or invalid fixed deployment configuration")
    path = Path(value["runtime_dir"])
    if not path.is_absolute() or path.resolve(strict=True) != path:
        raise ValueError("Runtime path must be canonical and absolute")
    return value


def execute(value, config, deployment):
    value = release(value)
    config = configuration(config)
    return deployment(
        Path(config["runtime_dir"]),
        config["compose_file"],
        project=config["project"],
        service=config["service"],
    ).run(value["image"], release=value)


def alarm(_signal, _frame):
    raise TimeoutError("Input deadline exceeded")


def main():
    try:
        if (
            len(sys.argv) != 1
            or os.geteuid() != 0
            or os.environ.get("SUDO_USER") != "iterprep-deploy"
        ):
            raise ValueError("Only the reviewed no-argument sudo capability is permitted")
        signal.signal(signal.SIGALRM, alarm)
        signal.alarm(5)
        data = sys.stdin.buffer.read(4097)
        signal.alarm(0)
        if len(data) > 4096:
            raise ValueError("Request exceeds bound")
        value = release(json.loads(data))
        for path in (
            CONFIG.parent,
            CONFIG,
            TOOL.parent.parent,
            TOOL.parent,
            TOOL,
            TOOL.with_name("check_modules.py"),
        ):
            protected(path)
        config = configuration(json.loads(CONFIG.read_bytes()))
        root = Path(config["runtime_dir"])
        for path in (root, root / config["compose_file"], root / ".env"):
            protected(path)
        for name in ("compose.override.yaml", ".deploy-state"):
            if (root / name).exists():
                protected(root / name)
        # Never inherit CI-controlled Docker/Python settings in the root capability.
        os.environ.clear()
        os.environ.update(
            {
                "PATH": "/usr/sbin:/usr/bin:/sbin:/bin",
                "HOME": "/root",
                "LANG": "C.UTF-8",
                "DOCKER_HOST": "unix:///var/run/docker.sock",
            }
        )
        os.chdir("/")
        # Compile the checked root-owned source, never a possibly stale __pycache__ entry.
        module = types.ModuleType("reviewed_deploy")
        module.__file__ = str(TOOL)
        exec(compile(TOOL.read_bytes(), str(TOOL), "exec"), module.__dict__)
        signal.signal(signal.SIGTERM, module.interrupted)
        signal.signal(signal.SIGHUP, module.interrupted)
        return execute(value, config, module.Deployment)
    except BaseException:
        print("Restricted deployment stopped (details suppressed)", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

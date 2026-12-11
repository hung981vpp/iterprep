#!/usr/bin/python3 -I
"""Root-owned OpenSSH ForceCommand; executes no client shell text."""

import json
import os
import re
import subprocess
import sys

COMMAND = re.compile(r"deploy ([1-9][0-9]{0,14}) ([0-9a-f]{40}) (sha256:[0-9a-f]{64})\Z")


def request(command):
    if len(command) > 300:
        raise ValueError("Oversized command")
    match = COMMAND.fullmatch(command)
    if not match or int(match[1]) >= 2**53:
        raise ValueError("Only the fixed deploy protocol is accepted")
    return {
        "sequence": int(match[1]),
        "source_sha": match[2],
        "image": "ghcr.io/hung981vpp/iterprep-api-private@" + match[3],
    }


def invoke(command, runner=subprocess.run):
    value = request(command)
    return runner(
        ["/usr/bin/sudo", "-n", "--", "/usr/local/sbin/iterprep-deploy"],
        input=json.dumps(value) + "\n",
        text=True,
        timeout=1800,
        check=False,
        env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"},
    ).returncode


def main():
    try:
        return invoke(os.environ.get("SSH_ORIGINAL_COMMAND", ""))
    except Exception:
        print("Deployment command rejected (details suppressed)", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

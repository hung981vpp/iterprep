"""OpenSSH over tailnet only; pinned host key and no interactive/forwarding access."""

import ipaddress
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path


def invoke(env, runner=subprocess.run):
    address = ipaddress.ip_address(env["STAGING_TS_IP"])
    if address not in ipaddress.ip_network("100.64.0.0/10"):
        raise ValueError("Only a Tailscale IPv4 destination is allowed")
    sequence, sha, digest = (env[k] for k in ("RELEASE_SEQUENCE", "RELEASE_SHA", "RELEASE_DIGEST"))
    if (
        not re.fullmatch(r"[1-9][0-9]{0,14}", sequence)
        or int(sequence) >= 2**53
        or not re.fullmatch(r"[0-9a-f]{40}", sha)
        or not re.fullmatch(r"sha256:[0-9a-f]{64}", digest)
    ):
        raise ValueError("Invalid immutable release")
    if not env["STAGING_SSH_PRIVATE_KEY"].strip() or not env["STAGING_SSH_KNOWN_HOSTS"].strip():
        raise ValueError("Missing SSH configuration")
    with tempfile.TemporaryDirectory(prefix="iterprep-cd-") as directory:
        key, hosts = Path(directory) / "key", Path(directory) / "known_hosts"
        for path, value in (
            (key, env["STAGING_SSH_PRIVATE_KEY"]),
            (hosts, env["STAGING_SSH_KNOWN_HOSTS"]),
        ):
            path.touch(mode=0o600)
            path.write_text(value.rstrip() + "\n")
        command = [
            "/usr/bin/ssh",
            "-F",
            "/dev/null",
            "-T",
            "-i",
            str(key),
            "-o",
            "BatchMode=yes",
            "-o",
            "IdentitiesOnly=yes",
            "-o",
            "IdentityAgent=none",
            "-o",
            "StrictHostKeyChecking=yes",
            "-o",
            "HostKeyAlias=iterprep-staging",
            "-o",
            "UserKnownHostsFile=" + str(hosts),
            "-o",
            "GlobalKnownHostsFile=/dev/null",
            "-o",
            "ClearAllForwardings=yes",
            "-o",
            "ConnectTimeout=15",
            "-o",
            "ServerAliveInterval=15",
            "-o",
            "ServerAliveCountMax=4",
            "-o",
            "LogLevel=ERROR",
            "iterprep-deploy@" + str(address),
            f"deploy {sequence} {sha} {digest}",
        ]
        safe_env = {k: env[k] for k in ("PATH", "HOME", "LANG") if k in env}
        return runner(
            command, env=safe_env, stdin=subprocess.DEVNULL, timeout=1800, check=False
        ).returncode


def main():
    try:
        return invoke(os.environ)
    except Exception:
        print("Restricted SSH deployment failed (details suppressed)", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

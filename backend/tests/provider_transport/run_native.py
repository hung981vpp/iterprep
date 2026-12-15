"""Offline CI-only Linux namespace runner. No host/VPS network configuration changes."""

import os
import subprocess
import sys
import sysconfig
import tempfile
from pathlib import Path


def main():
    if sys.platform != "linux":
        raise SystemExit("NOT_RUN: native namespace fixture requires Linux unshare/ip/sudo")
    if sys.argv[1:] != ["--inside"]:
        # No runtime keys, DSNs, proxy credentials or participant data cross this boundary.
        env = {"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LANG": "C.UTF-8"}
        subprocess.run(
            [
                "sudo",
                "--non-interactive",
                "unshare",
                "--net",
                "--",
                "/usr/bin/env",
                "LD_LIBRARY_PATH=" + sysconfig.get_config_var("LIBDIR"),
                sys.executable,
                str(Path(__file__).resolve()),
                "--inside",
            ],
            check=True,
            env=env,
        )
        return
    if os.readlink("/proc/self/ns/net") == os.readlink("/proc/1/ns/net"):
        raise SystemExit("Refusing to modify the host network namespace")
    subprocess.run(["ip", "link", "set", "lo", "up"], check=True)
    subprocess.run(["ip", "address", "add", "93.184.216.34/32", "dev", "lo"], check=True)
    subprocess.run(["ip", "address", "add", "100.64.0.7/32", "dev", "lo"], check=True)
    # This public-format fixture address exists ONLY on loopback in this namespace.
    # No external interface/default route; production public-address admission stays unchanged.
    backend = Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory(prefix="iterprep-offline-tls-") as folder:
        env = {
            "PATH": os.environ["PATH"],
            "LANG": "C.UTF-8",
            "HOME": folder,
            "LD_LIBRARY_PATH": sysconfig.get_config_var("LIBDIR"),
            "PYTHONPATH": str(backend),
            "ITERPREP_NATIVE_TRANSPORT": "1",
        }
        subprocess.run(
            [
                sys.executable,
                "-m",
                "pytest",
                "tests/provider_transport/native_cases.py",
                "-v",
                "--junitxml=" + folder + "/native.xml",
                "-o",
                "cache_dir=" + folder + "/cache",
            ],
            cwd=backend,
            env=env,
            check=True,
        )


if __name__ == "__main__":
    main()

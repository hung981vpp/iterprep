"""Validate example sudoers/sshd syntax locally when parsers exist; start no daemon."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

CD = Path(__file__).resolve().parents[1] / "cd"


@unittest.skipUnless(os.name == "posix", "Native configuration parsers require Linux")
class ConfigParserTests(unittest.TestCase):
    def test_sudoers_no_argument_capability_is_valid(self):
        binary = shutil.which("visudo") or "/usr/sbin/visudo"
        if not Path(binary).is_file():
            self.skipTest("visudo unavailable; operator must validate before installation")
        result = subprocess.run(
            [binary, "-cf", str(CD / "sudoers.example")],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_sshd_effective_match_forces_command_and_disables_forwarding(self):
        binary = shutil.which("sshd") or "/usr/sbin/sshd"
        if not Path(binary).is_file() or not shutil.which("ssh-keygen"):
            self.skipTest("sshd/ssh-keygen unavailable; operator must validate before installation")
        with tempfile.TemporaryDirectory() as directory:
            key = Path(directory) / "host_key"
            subprocess.run(
                ["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(key)],
                capture_output=True,
                check=True,
            )
            config = Path(directory) / "sshd_config"
            config.write_text(f"HostKey {key}\nUsePAM no\nInclude {CD / 'sshd.example.conf'}\n")
            result = subprocess.run(
                [
                    binary,
                    "-T",
                    "-f",
                    str(config),
                    "-C",
                    "user=iterprep-deploy,host=staging,addr=100.64.0.10",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            if "Missing privilege separation directory" in result.stderr:
                self.skipTest("Runner lacks /run/sshd; operator syntax check still required")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("forcecommand /opt/iterprep-deploy/cd/ssh_gate.py", result.stdout)
            self.assertIn("disableforwarding yes", result.stdout)
            self.assertIn("permittty no", result.stdout)
            self.assertIn("passwordauthentication no", result.stdout)


if __name__ == "__main__":
    unittest.main()

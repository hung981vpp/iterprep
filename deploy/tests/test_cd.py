"""CD trust boundaries and failure injection; no network, sudo, registry or VPS access."""

import hashlib
import importlib.util
import io
import json
import stat
import tempfile
import types
import unittest
import urllib.error
import zipfile
from pathlib import Path
from unittest.mock import patch

import test_runtime_deployment as fixtures

CD = Path(__file__).resolve().parents[1] / "cd"


def load(name):
    spec = importlib.util.spec_from_file_location(name, CD / (name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


receipt, gate, root, client = [
    load(name) for name in ("receipt", "ssh_gate", "root_deploy", "ssh_client")
]
SHA = "a" * 40
DIGEST = "sha256:" + "2" * 64
IMAGE = receipt.IMAGE + "@" + DIGEST


def release(sequence=20):
    return {"sequence": sequence, "source_sha": SHA, "image": IMAGE}


def published_fixture():
    env = {
        "GITHUB_REPOSITORY": receipt.REPO,
        "ITERPREP_SOURCE_SHA": SHA,
        "ITERPREP_IMAGE_TAG": receipt.IMAGE + ":sha-" + SHA,
        "ITERPREP_CHECKS_RUN_ID": "100",
        "ITERPREP_CHECKS_RUN_NUMBER": "20",
        "ITERPREP_CHECKS_RUN_ATTEMPT": "1",
        "GITHUB_RUN_ID": "200",
        "GITHUB_RUN_ATTEMPT": "1",
    }
    value = receipt.create("sha-tag: digest: " + DIGEST + " size: 1000", env)
    common = {
        "conclusion": "success",
        "status": "completed",
        "head_branch": "main",
        "head_repository": {"full_name": receipt.REPO},
        "run_attempt": 1,
    }
    published = {
        **common,
        "id": 200,
        "event": "workflow_run",
        "path": ".github/workflows/publish-backend.yml",
        "head_sha": "f" * 40,
    }
    checked = {
        **common,
        "id": 100,
        "event": "push",
        "path": ".github/workflows/checks.yml",
        "run_number": 20,
        "head_sha": SHA,
    }
    return value, published, checked, env


class ReceiptTests(unittest.TestCase):
    def test_exact_push_digest_is_bound_to_checked_source_not_publisher_head(self):
        value, published, checked, _ = published_fixture()
        self.assertNotEqual(published["head_sha"], checked["head_sha"])
        self.assertTrue(receipt.verify(value, published, checked, SHA))
        self.assertFalse(receipt.verify(value, published, checked, "b" * 40))

    def test_missing_or_ambiguous_push_digest_is_blocked(self):
        _, _, _, env = published_fixture()
        for log in ("", "digest: " + DIGEST + " digest: sha256:" + "3" * 64):
            with self.assertRaises(ValueError):
                receipt.create(log, env)
        env["ITERPREP_IMAGE_TAG"] = receipt.IMAGE + ":latest"
        with self.assertRaises(ValueError):
            receipt.create("digest: " + DIGEST, env)

    def test_fork_pr_manual_failed_attempt_and_source_mismatch_are_blocked(self):
        value, published, checked, _ = published_fixture()
        cases = [
            ("event", "pull_request"),
            ("event", "workflow_dispatch"),
            ("conclusion", "failure"),
            ("head_branch", "feature"),
            ("head_repository", {"full_name": "attacker/iterprep"}),
            ("run_attempt", 2),
            ("head_sha", "b" * 40),
            ("run_number", 99),
        ]
        for field, item in cases:
            bad = {**checked, field: item}
            with self.subTest(field=field), self.assertRaises(ValueError):
                receipt.verify(value, published, bad, SHA)
        with self.assertRaises(ValueError):
            receipt.verify(value, {**published, "event": "push"}, checked, SHA)

    def test_artifact_checksum_and_exact_filename(self):
        value, *_ = published_fixture()
        for filename, accepted in [
            ("published-image.json", True),
            ("../published-image.json", False),
        ]:
            buffer = io.BytesIO()
            with zipfile.ZipFile(buffer, "w") as archive:
                archive.writestr(filename, json.dumps(value))
            data = buffer.getvalue()
            digest = "sha256:" + hashlib.sha256(data).hexdigest()
            if accepted:
                self.assertEqual(receipt.unpack(data, digest), value)
            else:
                with self.assertRaises(ValueError):
                    receipt.unpack(data, digest)
            with self.assertRaises(ValueError):
                receipt.unpack(data, "sha256:" + "0" * 64)

    def test_run_attempt_artifact_resolution_and_stale_main(self):
        value, published, checked, _ = published_fixture()
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            archive.writestr("published-image.json", json.dumps(value))
        data = buffer.getvalue()
        item = {
            "id": 300,
            "name": "published-image-1",
            "expired": False,
            "workflow_run": {"id": 200},
            "digest": "sha256:" + hashlib.sha256(data).hexdigest(),
        }
        mapping = {
            "/actions/runs/200": published,
            "/actions/runs/100": checked,
            "/actions/runs/200/artifacts?per_page=100": {"artifacts": [item]},
            "/actions/artifacts/300/zip": data,
            "/commits/main": {"sha": SHA},
        }
        api = types.SimpleNamespace(request=lambda path, **_: mapping[path])
        event = {"repository": {"full_name": receipt.REPO}, "workflow_run": {"id": 200}}
        self.assertEqual(receipt.resolve(event, api)["image"], IMAGE)
        self.assertEqual(receipt.resolve(event, api)["sequence"], "20")
        mapping["/commits/main"] = {"sha": "b" * 40}
        self.assertEqual(receipt.resolve(event, api)["deploy"], "false")
        item["workflow_run"]["id"] = 999
        with self.assertRaises(ValueError):
            receipt.resolve(event, api)

    def test_artifact_redirect_does_not_forward_token(self):
        calls = []

        def open_request(request, **_):
            calls.append(request)
            if len(calls) == 1:
                raise urllib.error.HTTPError(
                    request.full_url,
                    302,
                    "redirect",
                    {"Location": "https://example.blob.core.windows.net/archive?signed=secret"},
                    None,
                )
            return io.BytesIO(b"archive")

        api = receipt.GitHub("synthetic-github-token")
        api.opener = types.SimpleNamespace(open=open_request)
        self.assertEqual(api.request("/actions/artifacts/300/zip", archive=True), b"archive")
        self.assertIsNotNone(calls[0].get_header("Authorization"))
        self.assertIsNone(calls[1].get_header("Authorization"))


class PrivilegeTests(unittest.TestCase):
    def test_gate_does_not_evaluate_shell_and_sudo_has_no_arguments(self):
        command = f"deploy 20 {SHA} {DIGEST}"
        captured = []

        def run(argv, **kwargs):
            captured.append((argv, kwargs))
            return types.SimpleNamespace(returncode=0)

        self.assertEqual(gate.invoke(command, run), 0)
        argv, kwargs = captured[0]
        self.assertEqual(argv, ["/usr/bin/sudo", "-n", "--", "/usr/local/sbin/iterprep-deploy"])
        self.assertEqual(json.loads(kwargs["input"]), release())
        for bad in (
            "",
            "sh",
            command + "; id",
            command + "\n",
            command + " --recover",
            command.replace("20", "-1", 1),
            "$(id)",
        ):
            with self.assertRaises(ValueError):
                gate.invoke(bad, run)
        self.assertEqual(len(captured), 1)

    def test_root_protocol_rejects_extra_paths_bool_sequence_and_public_image(self):
        self.assertEqual(root.release(release()), release())
        for change in (
            {"runtime_dir": "/tmp/evil"},
            {"sequence": True},
            {"image": IMAGE.replace("iterprep-api-private", "iterprep-api")},
            {"image": receipt.IMAGE + ":latest"},
        ):
            with self.assertRaises(ValueError):
                root.release({**release(), **change})

    def test_root_server_latch_defaults_disabled_and_paths_come_only_from_config(self):
        config = json.loads((CD / "deployment.example.json").read_text())
        with self.assertRaises(ValueError):
            root.configuration(config)
        with tempfile.TemporaryDirectory() as directory:
            config.update(enabled=True, runtime_dir=str(Path(directory).resolve()))
            calls = []

            class Deployer:
                def __init__(self, *args, **kwargs):
                    calls.append((args, kwargs))

                def run(self, image, **kwargs):
                    calls.append((image, kwargs))
                    return 0

            self.assertEqual(root.execute(release(), config, Deployer), 0)
            self.assertEqual(calls[0][1], {"project": "iterprep", "service": "iterprep-api"})
            self.assertEqual(calls[1], (IMAGE, {"release": release()}))

    def test_root_owned_code_and_config_permissions(self):
        for uid, mode, allowed in [
            (0, stat.S_IFREG | 0o600, True),
            (1000, stat.S_IFREG | 0o600, False),
            (0, stat.S_IFREG | 0o666, False),
            (0, stat.S_IFLNK | 0o777, False),
        ]:
            path = types.SimpleNamespace(
                lstat=lambda: types.SimpleNamespace(st_uid=uid, st_mode=mode)
            )
            if allowed:
                root.protected(path)
            else:
                with self.assertRaises(ValueError):
                    root.protected(path)

    def test_ssh_uses_pinned_host_no_shell_flags_and_no_secret_environment(self):
        env = {
            "STAGING_TS_IP": "100.64.0.10",
            "RELEASE_SEQUENCE": "20",
            "RELEASE_SHA": SHA,
            "RELEASE_DIGEST": DIGEST,
            "STAGING_SSH_PRIVATE_KEY": "synthetic-private-key",
            "STAGING_SSH_KNOWN_HOSTS": "iterprep-staging ssh-ed25519 synthetic",
            "GH_TOKEN": "synthetic-token",
            "PATH": "/usr/bin:/bin",
        }
        calls = []

        def run(argv, **kwargs):
            calls.append((argv, kwargs))
            self.assertNotIn("GH_TOKEN", kwargs["env"])
            self.assertNotIn("STAGING_SSH_PRIVATE_KEY", kwargs["env"])
            self.assertIn("StrictHostKeyChecking=yes", argv)
            self.assertEqual(argv[-1], f"deploy 20 {SHA} {DIGEST}")
            self.assertEqual(argv[1:3], ["-F", "/dev/null"])
            return types.SimpleNamespace(returncode=3)

        self.assertEqual(client.invoke(env, run), 3)
        for ip in ("1.2.3.4", "root@host", "100.64.0.1 -oProxyCommand=id"):
            with self.assertRaises(ValueError):
                client.invoke({**env, "STAGING_TS_IP": ip}, run)
        self.assertEqual(len(calls), 1)


class DeploymentOrderingTests(unittest.TestCase):
    setUp = fixtures.DeploymentTests.setUp
    deployment = fixtures.DeploymentTests.deployment
    unchanged_inputs = fixtures.DeploymentTests.unchanged_inputs

    def test_post_replacement_failure_rolls_back_and_blocks_older_release(self):
        self.fake.fail = "database"
        self.assertEqual(self.deployment().run(IMAGE, release=release(20)), 3)
        self.assertEqual(self.fake.running, fixtures.OLD)
        self.assertFalse((self.root / "compose.override.yaml").exists())
        self.assertEqual(
            json.loads((self.root / ".deploy-state/cd-watermark.json").read_bytes())["status"],
            "ROLLED_BACK",
        )
        self.fake.operations.clear()
        with self.assertRaises(fixtures.deploy.DeploymentError):
            self.deployment().run(IMAGE, release=release(19))
        self.assertEqual(self.fake.operations, [])
        events = [
            json.loads(line) for line in self.output.getvalue().splitlines() if line.startswith("{")
        ]
        self.assertIn(
            {"stage": "database_modules", "status": "fail"},
            [{k: e[k] for k in ("stage", "status")} for e in events],
        )
        self.assertIn(
            {"stage": "rollback", "status": "pass"},
            [{k: e[k] for k in ("stage", "status")} for e in events],
        )
        self.unchanged_inputs()

    def test_success_replay_does_not_issue_second_replacement_and_conflicts_are_blocked(self):
        self.assertEqual(self.deployment().run(IMAGE, release=release(20)), 0)
        count = self.fake.up_count
        self.assertEqual(self.deployment().run(IMAGE, release=release(20)), 0)
        self.assertEqual(self.fake.up_count, count)
        with self.assertRaises(fixtures.deploy.DeploymentError):
            self.deployment().run(fixtures.OLD, release={**release(), "image": fixtures.OLD})
        self.assertEqual(self.fake.up_count, count)

    def test_failed_release_exact_retry_is_allowed_but_different_digest_is_not(self):
        self.fake.fail = "health"
        self.assertEqual(self.deployment().run(IMAGE, release=release()), 3)
        self.fake.fail = None
        self.assertEqual(self.deployment().run(IMAGE, release=release()), 0)
        self.unchanged_inputs()

    def test_lost_log_transport_does_not_stop_automatic_rollback(self):
        self.fake.fail = "database"
        with patch("builtins.print", side_effect=BrokenPipeError("synthetic closed log")):
            self.assertEqual(self.deployment().run(IMAGE, release=release()), 3)
        self.assertEqual(self.fake.running, fixtures.OLD)
        self.assertFalse((self.root / "compose.override.yaml").exists())
        self.unchanged_inputs()

    def test_success_replay_does_not_undo_a_manual_rollback(self):
        self.assertEqual(self.deployment().run(IMAGE, release=release()), 0)
        self.assertEqual(self.deployment().run(fixtures.OLD), 0)
        count = self.fake.up_count
        with self.assertRaises(fixtures.deploy.DeploymentError):
            self.deployment().run(IMAGE, release=release())
        self.assertEqual(self.fake.up_count, count)


if __name__ == "__main__":
    unittest.main()

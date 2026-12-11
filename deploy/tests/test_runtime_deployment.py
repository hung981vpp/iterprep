"""Fault-injection tests: no real Docker, GHCR, Supabase, secrets or deployments."""

import contextlib
import copy
import importlib.util
import io
import json
import multiprocessing
import os
import signal
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

RUNTIME = Path(__file__).resolve().parents[1] / "runtime"
spec = importlib.util.spec_from_file_location("runtime_deploy", RUNTIME / "deploy.py")
deploy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(deploy)
REPO = deploy.REPOSITORY
OLD = REPO + "@sha256:" + "1" * 64
NEW = REPO + "@sha256:" + "2" * 64
OLD_ID = "sha256:" + "a" * 64
NEW_ID = "sha256:" + "b" * 64
SECRET = "synthetic-password-that-must-not-appear"


def child_lock(path, ready, release):
    with deploy.DeploymentLock(Path(path)):
        ready.set()
        release.wait(20)


class FakeDocker:
    def __init__(self, root):
        self.root = root
        self.running = OLD
        self.fail = None
        self.operations = []
        self.switches = []
        self.up_count = 0
        self.context = "unix:///var/run/docker.sock"
        self.after_pull = None
        self.after_switch = None
        self.working_dir = str(root)
        self.bad_digest = False

    def effective(self, args):
        result = None
        for index, word in enumerate(args):
            if word == "-f":
                current = json.loads(Path(args[index + 1]).read_bytes())
                if result is None:
                    result = current
                else:
                    result["services"]["iterprep-api"].update(current["services"]["iterprep-api"])
        if "--project-name" in args:
            result["name"] = args[args.index("--project-name") + 1]
        return result

    def __call__(self, args, **kwargs):
        self.operations.append(copy.deepcopy(args))
        if args[:2] == ["context", "inspect"]:
            return json.dumps([{"Endpoints": {"docker": {"Host": self.context}}}])
        if args[0] == "pull":
            if self.fail == "pull":
                raise deploy.DeploymentError(SECRET)
            if self.after_pull:
                self.after_pull()
            return ""
        if args[:2] == ["image", "inspect"]:
            image = args[2]
            old = image == OLD
            return json.dumps(
                [
                    {
                        "Id": OLD_ID if old else NEW_ID,
                        "Config": {"User": "appuser"},
                        "RepoDigests": [OLD] if not old and self.bad_digest else [image],
                        "Os": "linux",
                        "Architecture": "amd64",
                    }
                ]
            )
        if args[:2] == ["container", "inspect"]:
            return json.dumps(
                [
                    {
                        "Image": OLD_ID if self.running == OLD else NEW_ID,
                        "Config": {
                            "Labels": {
                                "com.docker.compose.project": "iterprep",
                                "com.docker.compose.service": "iterprep-api",
                                "com.docker.compose.project.working_dir": self.working_dir,
                            }
                        },
                        "State": {"Running": True, "Health": {"Status": "healthy"}},
                    }
                ]
            )
        if args[0] == "compose":
            config = self.effective(args)
            if "config" in args:
                return json.dumps(config)
            if "ps" in args:
                return "existing-container-id\n"
            if "up" in args:
                assert "--no-build" in args and "--no-deps" in args
                assert args[args.index("--pull") + 1] == "never"
                self.up_count += 1
                self.running = config["services"]["iterprep-api"]["image"]
                self.switches.append(self.running)
                if self.running == NEW and self.after_switch:
                    self.after_switch()
                if self.running == NEW and self.fail in ("up", "signal"):
                    if self.fail == "signal":
                        raise KeyboardInterrupt
                    raise deploy.DeploymentError(
                        SECRET
                    )  # Already switched: simulate partial failure.
                if self.running == OLD and self.fail == "rollback":
                    raise deploy.DeploymentError(SECRET)
                return ""
        if args[0] == "exec":
            if self.running == NEW:
                probe = kwargs.get("input_text")
                if (
                    self.fail in ("health", "rollback")
                    and not probe
                    or self.fail == "database"
                    and probe
                ):
                    raise deploy.DeploymentError(SECRET)
            return "PASS"
        raise AssertionError("Unexpected fake Docker command: " + repr(args))


class DeploymentTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.base = self.root / "compose.yaml"
        self.base.write_text(
            json.dumps(
                {
                    "name": "iterprep",
                    "services": {
                        "iterprep-api": {
                            "image": OLD,
                            "environment": {"DATABASE_URL": SECRET},
                        }
                    },
                }
            )
        )
        (self.root / ".env").write_text("PASSWORD=" + SECRET)
        self.original_base = self.base.read_bytes()
        self.original_env = (self.root / ".env").read_bytes()
        self.fake = FakeDocker(self.root)
        self.output = io.StringIO()
        self.out_context = contextlib.redirect_stdout(self.output)
        self.err_context = contextlib.redirect_stderr(self.output)
        self.out_context.__enter__()
        self.err_context.__enter__()
        self.addCleanup(self.out_context.__exit__, None, None, None)
        self.addCleanup(self.err_context.__exit__, None, None, None)
        # Orchestration tests run on Windows too; Linux CI uses real fsync/flock.
        if os.name != "posix":
            self.fs = patch.object(deploy, "fsync_directory")
            self.lock = patch.object(deploy, "DeploymentLock", lambda _: contextlib.nullcontext())
            self.fs.start()
            self.lock.start()
            self.addCleanup(self.fs.stop)
            self.addCleanup(self.lock.stop)

    def deployment(self, **kwargs):
        return deploy.Deployment(
            self.root, "compose.yaml", project="iterprep", runner=self.fake, **kwargs
        )

    def unchanged_inputs(self):
        self.assertEqual(self.base.read_bytes(), self.original_base)
        self.assertEqual((self.root / ".env").read_bytes(), self.original_env)
        self.assertNotIn(SECRET, self.output.getvalue())
        for path in (self.root / ".deploy-state").glob("*.json"):
            self.assertNotIn(SECRET, path.read_text())

    def test_success_pins_digest_and_records_previous_image_without_secrets(self):
        self.assertEqual(self.deployment().run(NEW), 0)
        self.assertEqual(self.fake.running, NEW)
        override = json.loads((self.root / "compose.override.yaml").read_bytes())
        self.assertEqual(override, {"services": {"iterprep-api": {"image": NEW}}})
        history = list((self.root / ".deploy-state").glob("*.json"))
        self.assertEqual(len(history), 1)
        record = json.loads(history[0].read_bytes())
        self.assertEqual(record["previous_image"], OLD)
        self.assertEqual(record["previous_id"], OLD_ID)
        self.assertEqual(record["outcome"], "SUCCEEDED")
        self.unchanged_inputs()

    def test_invalid_digest_and_public_repo_never_reach_docker(self):
        for invalid in [
            "latest",
            REPO + ":sha-" + "f" * 40,
            "ghcr.io/hung981vpp/iterprep-api@sha256:" + "2" * 64,
            "sha256:" + "x" * 64,
            "sha256:" + "2" * 63,
            NEW + "\n",
        ]:
            with self.subTest(invalid=invalid), self.assertRaises(deploy.DeploymentError):
                self.deployment().run(invalid)
        self.assertEqual(self.fake.operations, [])

    def test_pull_failure_keeps_running_container_and_image_config(self):
        self.fake.fail = "pull"
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertEqual(self.fake.running, OLD)
        self.assertFalse((self.root / "compose.override.yaml").exists())
        self.assertEqual(self.fake.up_count, 0)
        self.unchanged_inputs()

    def test_health_database_partial_up_and_signal_failures_restore_absent_override(self):
        for failure in ("health", "database", "up", "signal"):
            with self.subTest(failure=failure):
                self.fake.fail = failure
                self.assertEqual(self.deployment().run(NEW), 3)
                self.assertEqual(self.fake.running, OLD)
                self.assertFalse((self.root / "compose.override.yaml").exists())
                self.assertEqual(self.fake.switches[-2:], [NEW, OLD])
                self.assertFalse((self.root / ".deploy-state/pending.json").exists())
                self.unchanged_inputs()

    def test_failure_restores_exact_existing_override_bytes_before_container_recreation(self):
        before = ('{ "services": { "iterprep-api": { "image": "' + OLD + '" } } }\n').encode()
        (self.root / "compose.override.yaml").write_bytes(before)
        self.fake.fail = "database"
        self.assertEqual(self.deployment().run(NEW), 3)
        self.assertEqual((self.root / "compose.override.yaml").read_bytes(), before)
        self.assertEqual(self.fake.switches, [NEW, OLD])
        self.unchanged_inputs()

    def test_failed_rollback_retains_journal_then_next_invocation_recovers_only(self):
        self.fake.fail = "rollback"
        self.assertEqual(self.deployment().run(NEW), 4)
        self.assertTrue((self.root / ".deploy-state/pending.json").exists())
        self.fake.fail = None
        self.fake.operations.clear()
        self.assertEqual(self.deployment().run(NEW), 3)
        self.assertEqual(self.fake.running, OLD)
        self.assertFalse((self.root / ".deploy-state/pending.json").exists())
        self.assertFalse(any(op[0] == "pull" for op in self.fake.operations))
        self.unchanged_inputs()

    def test_recovery_rejects_different_project_and_keeps_pending(self):
        self.fake.fail = "rollback"
        self.assertEqual(self.deployment().run(NEW), 4)
        with self.assertRaises(deploy.DeploymentError):
            deploy.Deployment(self.root, "compose.yaml", project="different", runner=self.fake).run(
                NEW
            )
        self.assertTrue((self.root / ".deploy-state/pending.json").exists())

    def test_base_config_drift_during_pull_aborts_without_switching(self):
        self.fake.after_pull = lambda: self.base.write_text(self.base.read_text() + " ")
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertEqual(self.fake.up_count, 0)
        self.assertFalse((self.root / "compose.override.yaml").exists())

    def test_unmanaged_override_with_secrets_is_not_overwritten(self):
        path = self.root / "compose.override.yaml"
        content = json.dumps(
            {"services": {"iterprep-api": {"image": OLD, "environment": {"PASSWORD": SECRET}}}}
        ).encode()
        path.write_bytes(content)
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertEqual(path.read_bytes(), content)
        self.assertEqual(self.fake.up_count, 0)

    def test_remote_docker_context_is_rejected_without_pull_or_switch(self):
        self.fake.context = "ssh://unapproved-host"
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertEqual(self.fake.up_count, 0)
        self.assertFalse(any(op[0] == "pull" for op in self.fake.operations))

    def test_foreign_working_directory_is_blocked_before_pull(self):
        self.fake.working_dir = "/different-runtime"
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertFalse(any(op[0] == "pull" for op in self.fake.operations))
        self.assertEqual(self.fake.up_count, 0)

    def test_wrong_pulled_digest_is_blocked_before_config_change(self):
        self.fake.bad_digest = True
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertEqual(self.fake.up_count, 0)
        self.assertFalse((self.root / "compose.override.yaml").exists())

    def test_recover_with_no_pending_does_not_recreate_or_pull(self):
        self.assertEqual(self.deployment().run(None, recover_only=True), 0)
        self.assertEqual(self.fake.up_count, 0)
        self.assertFalse(any(op[0] == "pull" for op in self.fake.operations))

    @unittest.skipUnless(
        os.name == "posix", "Native POSIX filesystem/locking test runs in Linux CI"
    )
    def test_symlink_managed_file_is_rejected(self):
        external = self.root / "do-not-touch"
        external.write_text("untouched")
        (self.root / "compose.override.yaml").symlink_to(external)
        with self.assertRaises(deploy.DeploymentError):
            self.deployment().run(NEW)
        self.assertEqual(external.read_text(), "untouched")


def child_deployment(directory, ready, result):
    fake = FakeDocker(Path(directory))

    def wait_for_signal():
        ready.set()
        time.sleep(20)

    fake.after_switch = wait_for_signal
    signal.signal(signal.SIGTERM, deploy.interrupted)
    instance = deploy.Deployment(Path(directory), "compose.yaml", project="iterprep", runner=fake)
    result.put((instance.run(NEW), fake.running))


@unittest.skipUnless(os.name == "posix", "Real process flock test requires Linux/POSIX")
class NativeLockTests(unittest.TestCase):
    def test_two_processes_cannot_deploy_concurrently_and_lock_is_released_after_exit(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "compose.yaml").write_text(
                json.dumps({"name": "iterprep", "services": {"iterprep-api": {"image": OLD}}})
            )
            fake = FakeDocker(root)
            instance = deploy.Deployment(root, "compose.yaml", project="iterprep", runner=fake)
            path = instance.state / "deployment.lock"
            ctx = multiprocessing.get_context("spawn")
            ready, release = ctx.Event(), ctx.Event()
            process = ctx.Process(target=child_lock, args=(str(path), ready, release))
            process.start()
            try:
                self.assertTrue(ready.wait(10))
                with self.assertRaises(deploy.Busy):
                    instance.run(NEW)
                self.assertEqual(fake.operations, [])
            finally:
                release.set()
                process.join(10)
                if process.is_alive():
                    process.terminate()
                    process.join(5)
            self.assertEqual(process.exitcode, 0)
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(instance.run(NEW), 0)

    def test_sigterm_after_switch_restores_container_and_image_override(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "compose.yaml").write_text(
                json.dumps({"name": "iterprep", "services": {"iterprep-api": {"image": OLD}}})
            )
            ctx = multiprocessing.get_context("spawn")
            ready, result = ctx.Event(), ctx.Queue()
            process = ctx.Process(target=child_deployment, args=(directory, ready, result))
            process.start()
            try:
                self.assertTrue(ready.wait(10))
                self.assertTrue((root / ".deploy-state/pending.json").exists())
                os.kill(process.pid, signal.SIGTERM)
                process.join(10)
                self.assertEqual(process.exitcode, 0)
                self.assertEqual(result.get(timeout=5), (3, OLD))
                self.assertFalse((root / "compose.override.yaml").exists())
                self.assertFalse((root / ".deploy-state/pending.json").exists())
            finally:
                if process.is_alive():
                    process.terminate()
                    process.join(5)


if __name__ == "__main__":
    unittest.main()

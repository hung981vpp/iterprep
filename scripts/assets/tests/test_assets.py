"""Synthetic local tests and tracked-inventory guards; no R2/public-network operations."""

import contextlib
import copy
import hashlib
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import asset_manifest as manifest  # noqa: E402
import download  # noqa: E402
import inventory  # noqa: E402
import upload  # noqa: E402


def entry(path, data):
    digest = hashlib.sha256(data).hexdigest()
    return {
        "local_path": path,
        "sha256": digest,
        "size_bytes": len(data),
        "object_key": manifest.object_key(path, digest),
        "content_type": manifest.TYPES[Path(path).suffix],
    }


def fixture():
    contents = {
        "mobile/assets/auth/example.png": b"synthetic-png",
        "admin_web/web/favicon.png": b"synthetic-icon",
    }
    files = [entry(path, data) for path, data in contents.items()]
    value = {
        "schema_version": 1,
        "bucket": manifest.BUCKET,
        "public_base_url": manifest.PUBLIC_BASE,
        "key_scheme": manifest.SCHEME,
        "asset_count": len(files),
        "total_size_bytes": sum(len(v) for v in contents.values()),
        "files": files,
    }
    return value, contents


class ManifestTests(unittest.TestCase):
    def test_real_r2_managed_manifest_has_no_tracked_images_and_restored_bytes_match(self):
        expected = inventory.build(manifest.REPO)
        self.assertEqual(manifest.load(), expected)
        self.assertEqual(inventory.tracked_images(manifest.REPO), [])
        inventory.metadata(manifest.REPO, expected)
        inventory.verify_local(manifest.REPO, expected)
        self.assertEqual(expected["asset_count"], 50)
        self.assertEqual(expected["total_size_bytes"], 7318747)
        self.assertEqual(len({e["object_key"] for e in expected["files"]}), 50)
        self.assertEqual(len({e["sha256"] for e in expected["files"]}), 39)
        paths = [e["local_path"] for e in expected["files"]]
        ignored = subprocess.check_output(
            ["git", "check-ignore", "--no-index", "--stdin", "-z"],
            cwd=manifest.REPO,
            input=("\0".join(paths) + "\0").encode(),
        )
        self.assertEqual(set(ignored.decode().strip("\0").split("\0")), set(paths))
        self.assertIn(inventory.ignore_block(expected), (manifest.REPO / ".gitignore").read_text())

    def test_unsupported_bucket_host_version_totals_and_immutable_key_are_rejected(self):
        value, _ = fixture()
        for change in (
            {"bucket": "iterprep-staging"},
            {"public_base_url": "https://evil.invalid"},
            {"public_base_url": "http://assets.tracnghiem247.click"},
            {"schema_version": True},
            {"schema_version": 2},
            {"asset_count": 99},
            {"total_size_bytes": 1},
        ):
            with self.subTest(change=change), self.assertRaises(manifest.AssetError):
                manifest.validate({**value, **change})
        changed = copy.deepcopy(value)
        changed["files"][0]["object_key"] = "mutable/latest.png"
        with self.assertRaises(manifest.AssetError):
            manifest.validate(changed)

    def test_portable_path_traversal_and_case_collision_rejected(self):
        for name in (
            "../outside.png",
            "/mobile/test.png",
            "mobile/../test.png",
            "mobile//test.png",
            "mobile/.env",
            "mobile/a.png:secret",
            "mobile/CON.png",
            "mobile/a./b.png",
            "mobile\\evil.png",
            "backend/image.png",
        ):
            with self.subTest(name=name), self.assertRaises(manifest.AssetError):
                manifest.validate_path(name)
        value, _ = fixture()
        value["files"][1] = {**value["files"][0]}
        with self.assertRaises(manifest.AssetError):
            manifest.validate(value)

    def test_windows_case_collision_rejected_even_with_distinct_immutable_keys(self):
        value, _ = fixture()
        first = value["files"][0]
        second = {**first, "local_path": "mobile/assets/auth/EXAMPLE.png"}
        second["object_key"] = manifest.object_key(second["local_path"], second["sha256"])
        value.update(files=[first, second], total_size_bytes=2 * first["size_bytes"])
        with self.assertRaises(manifest.AssetError):
            manifest.validate(value)
        second["local_path"] = "mobile/assets/auth/second.png"
        second["object_key"] = manifest.object_key(second["local_path"], second["sha256"])
        self.assertEqual(manifest.validate(value)["asset_count"], 2)

    def test_change_of_bytes_changes_object_identity_without_mutating_local_path(self):
        a, b = entry("mobile/a.png", b"one"), entry("mobile/a.png", b"two")
        self.assertEqual(a["local_path"], b["local_path"])
        self.assertNotEqual(a["object_key"], b["object_key"])


class InventoryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        self.value, self.contents = fixture()
        (self.root / "assets").mkdir()
        (self.root / "docs").mkdir()
        import json

        self.raw = (json.dumps(self.value, indent=2) + "\n").encode()
        (self.root / "assets/manifest.json").write_bytes(self.raw)
        (self.root / ".gitignore").write_text(inventory.ignore_block(self.value) + "\n")
        (self.root / "docs/asset-inventory.md").write_text(inventory.report(self.value))

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root)

    def test_manifest_survives_empty_git_image_index_and_metadata_refresh(self):
        self.assertEqual(inventory.build(self.root), self.value)
        inventory.metadata(self.root, self.value)
        inventory.metadata(self.root, self.value, write=True)
        self.assertEqual((self.root / "assets/manifest.json").read_bytes(), self.raw)
        self.assertEqual(inventory.tracked_images(self.root), [])
        with self.assertRaises(FileNotFoundError):
            inventory.verify_local(self.root, self.value)
        for path, data in self.contents.items():
            target = self.root / path
            target.parent.mkdir(parents=True)
            target.write_bytes(data)
        inventory.verify_local(self.root, self.value)
        (self.root / next(iter(self.contents))).write_bytes(b"changed")
        with self.assertRaises(manifest.AssetError):
            inventory.verify_local(self.root, self.value)

    def test_any_forced_tracked_image_is_rejected_even_if_in_manifest(self):
        for path in (next(iter(self.contents)), "mobile/new.JPEG", "admin_web/new.HEIC"):
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"synthetic")
            self.git("add", "-f", "--", path)
            with self.assertRaises(manifest.AssetError):
                inventory.build(self.root)
        self.assertEqual(len(inventory.tracked_images(self.root)), 3)

    def test_unknown_untracked_image_requires_manifest_workflow(self):
        target = self.root / "mobile/new.png"
        target.parent.mkdir()
        target.write_bytes(b"synthetic")
        with self.assertRaises(manifest.AssetError):
            inventory.build(self.root)

    def test_metadata_drift_is_rejected_and_never_rehashes_manifest(self):
        ignore = self.root / ".gitignore"
        ignore.write_text(
            inventory.ignore_block(self.value).replace("/admin_web/web/favicon.png", "/other.png")
        )
        with self.assertRaises(manifest.AssetError):
            inventory.metadata(self.root, self.value)
        inventory.metadata(self.root, self.value, write=True)
        inventory.metadata(self.root, self.value)
        self.assertEqual((self.root / "assets/manifest.json").read_bytes(), self.raw)


class DownloadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.value, self.contents = fixture()
        self.output = io.StringIO()
        self.redirect = contextlib.redirect_stdout(self.output)
        self.redirect.__enter__()
        self.addCleanup(self.redirect.__exit__, None, None, None)

    def fetch(self, item):
        return self.contents[item["local_path"]]

    def test_clean_missing_asset_restore_then_idempotent_without_credentials_or_network(self):
        with patch.dict(os.environ, {}, clear=True):
            result = download.restore(self.root, self.value, fetch=self.fetch)
        self.assertEqual(result["downloaded"], 2)
        for path, expected in self.contents.items():
            self.assertEqual((self.root / path).read_bytes(), expected)

        def trap(_):
            self.fail("Valid local assets must not hit the network")

        self.assertEqual(download.restore(self.root, self.value, fetch=trap)["verified_local"], 2)
        self.assertEqual(list(self.root.rglob(".iterprep-asset-*")), [])

    def test_fresh_checkout_requires_all_missing_then_downloads_every_image(self):
        result = download.restore(self.root, self.value, require_missing=True, fetch=self.fetch)
        self.assertEqual(result, {"verified_local": 0, "downloaded": 2, "verified_public": 0})
        with self.assertRaises(manifest.AssetError):
            download.restore(
                self.root,
                self.value,
                require_missing=True,
                fetch=lambda _: self.fail("Fresh guard must fail before network"),
            )

    def test_fresh_guard_preflights_whole_selection_and_preserves_existing_files(self):
        existing = self.root / self.value["files"][-1]["local_path"]
        existing.parent.mkdir(parents=True)
        existing.write_bytes(b"local edit")
        with self.assertRaises(manifest.AssetError):
            download.restore(
                self.root,
                self.value,
                require_missing=True,
                fetch=lambda _: self.fail("Must not fetch first image before checking last"),
            )
        self.assertEqual(existing.read_bytes(), b"local edit")
        self.assertFalse((self.root / self.value["files"][0]["local_path"]).exists())

    def test_fresh_guard_rejects_incompatible_modes_and_concurrent_local_skip(self):
        for kwargs in ({"repair": True}, {"verify_public": True}):
            with self.assertRaises(manifest.AssetError):
                download.restore(self.root, self.value, require_missing=True, **kwargs)

        def appear(item):
            path = self.root / item["local_path"]
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(self.fetch(item))
            return self.fetch(item)

        with self.assertRaises(manifest.AssetError):
            download.restore(self.root, self.value, require_missing=True, fetch=appear)

    def test_sha_or_size_mismatch_and_http_failure_write_no_asset(self):
        for fetch in (lambda _: b"wrong", lambda _: b"x" * 999):
            with self.assertRaises(manifest.AssetError):
                download.restore(self.root, self.value, fetch=fetch)
            self.assertEqual(list(self.root.rglob("*.png")), [])
        with self.assertRaises(OSError):
            download.restore(
                self.root, self.value, fetch=lambda _: (_ for _ in ()).throw(OSError("offline"))
            )
        self.assertEqual(list(self.root.rglob("*.png")), [])

    def test_local_edits_preserved_by_default_and_bad_repair_cannot_overwrite(self):
        target = self.root / self.value["files"][0]["local_path"]
        target.parent.mkdir(parents=True)
        target.write_bytes(b"local edit")
        with self.assertRaises(manifest.AssetError):
            download.restore(self.root, self.value, fetch=self.fetch)
        self.assertEqual(target.read_bytes(), b"local edit")
        with self.assertRaises(manifest.AssetError):
            download.restore(self.root, self.value, repair=True, fetch=lambda _: b"invalid")
        self.assertEqual(target.read_bytes(), b"local edit")
        self.assertEqual(
            download.restore(self.root, self.value, repair=True, fetch=self.fetch)["downloaded"], 2
        )

    def test_edit_appearing_during_fetch_is_preserved(self):
        def fetch(item):
            target = self.root / item["local_path"]
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"concurrent local edit")
            return self.contents[item["local_path"]]

        with self.assertRaises(manifest.AssetError):
            download.restore(self.root, self.value, fetch=fetch)
        self.assertEqual(
            (self.root / self.value["files"][0]["local_path"]).read_bytes(),
            b"concurrent local edit",
        )

    def test_public_verification_fetches_every_url_without_writing(self):
        result = download.restore(self.root, self.value, verify_public=True, fetch=self.fetch)
        self.assertEqual(result["verified_public"], 2)
        self.assertEqual(list(self.root.iterdir()), [])

    def test_app_filter_and_url_encoding(self):
        self.assertEqual(
            download.restore(self.root, self.value, app="mobile", fetch=self.fetch)["downloaded"], 1
        )
        self.assertFalse((self.root / "admin_web").exists())
        image = entry("mobile/ios/Icon@2x.png", b"image")
        self.assertIn("Icon%402x.png", manifest.public_url(image))
        self.assertTrue(manifest.public_url(image).startswith(manifest.PUBLIC_BASE + "/"))

    def test_shared_manifest_asset_is_restored_once_with_the_app(self):
        shared = next(p for p in self.contents if p.startswith("mobile/"))
        result = download.restore(
            self.root,
            self.value,
            app="admin_web",
            include=[shared, shared],
            require_missing=True,
            fetch=self.fetch,
        )
        self.assertEqual(result["downloaded"], 2)
        self.assertEqual((self.root / shared).read_bytes(), self.contents[shared])

    def test_unapproved_shared_asset_fails_before_fetch_or_write(self):
        with self.assertRaises(manifest.AssetError):
            download.restore(
                self.root,
                self.value,
                app="admin_web",
                include=["mobile/assets/unapproved.png"],
                fetch=lambda _: self.fail("Unknown asset must not be fetched"),
            )
        self.assertEqual(list(self.root.iterdir()), [])

    def test_public_http_has_no_auth_and_rejects_redirects_and_wrong_length(self):
        item = self.value["files"][0]
        data = self.fetch(item)

        class Response(io.BytesIO):
            status = 200
            headers = {"Content-Length": str(len(data))}

        calls = []

        def open_request(request, **kwargs):
            calls.append(request)
            self.assertIsNone(request.get_header("Authorization"))
            self.assertEqual(request.get_header("Accept-encoding"), "identity")
            return Response(data)

        opener = type("Opener", (), {"open": staticmethod(open_request)})()
        with patch.object(download.urllib.request, "build_opener", return_value=opener):
            self.assertEqual(download.public_get(item), data)
            Response.headers = {"Content-Length": "999"}
            with self.assertRaises(manifest.AssetError):
                download.public_get(item)
        self.assertIsNone(download.NoRedirect().redirect_request(None))
        self.assertEqual(len(calls), 2)

    def test_symlink_cannot_escape_checkout(self):
        with tempfile.TemporaryDirectory() as other:
            link = self.root / "mobile"
            try:
                link.symlink_to(other, target_is_directory=True)
            except (OSError, NotImplementedError):
                self.skipTest("OS does not permit creating a symlink for this test")
            with self.assertRaises(manifest.AssetError):
                download.restore(self.root, self.value, fetch=self.fetch)
            self.assertEqual(list(Path(other).iterdir()), [])


class PreconditionFailed(Exception):
    response = {"Error": {"Code": "PreconditionFailed"}}


class FakeR2:
    def __init__(self):
        self.objects, self.puts, self.gets = {}, [], []

    def put_object(self, **kwargs):
        self.puts.append(kwargs)
        assert kwargs["Bucket"] == "iterprep-assets" and kwargs["IfNoneMatch"] == "*"
        if kwargs["Key"] in self.objects:
            raise PreconditionFailed
        self.objects[kwargs["Key"]] = (kwargs["Body"], kwargs["Metadata"], kwargs["ContentType"])

    def get_object(self, **kwargs):
        self.gets.append(kwargs)
        assert kwargs["Bucket"] == "iterprep-assets"
        data, metadata, content_type = self.objects[kwargs["Key"]]
        return {"Body": io.BytesIO(data), "Metadata": metadata, "ContentType": content_type}


class UploadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.value, self.contents = fixture()
        for name, data in self.contents.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        self.client = FakeR2()
        self.output = io.StringIO()
        self.redirect = contextlib.redirect_stdout(self.output)
        self.redirect.__enter__()
        self.addCleanup(self.redirect.__exit__, None, None, None)
        # Fake writes only; production --apply remains blocked in CI.
        self.env = patch.dict(os.environ, {"CI": "false"})
        self.env.start()
        self.addCleanup(self.env.stop)

    def test_dry_run_default_needs_no_sdk_env_credentials_or_client(self):
        with (
            patch.dict(os.environ, {}, clear=True),
            patch.object(upload, "r2_client", side_effect=AssertionError),
            patch.object(upload, "apply_credentials", side_effect=AssertionError),
        ):
            result = upload.upload(self.root, self.value)
        self.assertTrue(result["dry_run"])
        self.assertEqual(result["uploaded"], 0)
        self.assertEqual(self.client.puts, [])

    def write_env(self, text):
        path = self.root / "assets" / ".env"
        path.parent.mkdir(exist_ok=True)
        path.write_bytes(text.replace("\n", "\r\n").encode("utf-8-sig"))

    def test_apply_reads_literal_allowlisted_file_without_exporting_environment(self):
        self.write_env(
            "# synthetic only\nexport R2_ASSETS_ENDPOINT=https://example.invalid\n"
            "R2_ASSETS_ACCESS_KEY_ID='synthetic-id' # comment\n"
            'R2_ASSETS_SECRET_ACCESS_KEY="literal-$HOME-$(ignored)"\n'
            "UNRELATED_SECRET=not-forwarded\n"
        )
        with patch.dict(os.environ, {"CI": "false"}, clear=True):
            with patch.object(upload, "r2_client", return_value=self.client) as client:
                result = upload.upload(self.root, self.value, apply=True)
            self.assertEqual(result["uploaded"], 2)
            client.assert_called_once_with(
                {
                    "R2_ASSETS_ENDPOINT": "https://example.invalid",
                    "R2_ASSETS_ACCESS_KEY_ID": "synthetic-id",
                    "R2_ASSETS_SECRET_ACCESS_KEY": "literal-$HOME-$(ignored)",
                }
            )
            self.assertNotIn("R2_ASSETS_ACCESS_KEY_ID", os.environ)
        self.assertNotIn("synthetic-id", self.output.getvalue())
        self.assertNotIn("literal-$HOME", self.output.getvalue())

    def test_environment_wins_per_key_including_empty_values(self):
        self.write_env(
            "R2_ASSETS_ENDPOINT=https://file.invalid\n"
            "R2_ASSETS_ACCESS_KEY_ID=file-id\nR2_ASSETS_SECRET_ACCESS_KEY=file-secret\n"
        )
        values = upload.apply_credentials(
            self.root, {"R2_ASSETS_ENDPOINT": "https://env.invalid", "R2_ASSETS_ACCESS_KEY_ID": ""}
        )
        self.assertEqual(values["R2_ASSETS_ENDPOINT"], "https://env.invalid")
        self.assertEqual(values["R2_ASSETS_ACCESS_KEY_ID"], "")
        self.assertEqual(values["R2_ASSETS_SECRET_ACCESS_KEY"], "file-secret")
        with patch.object(Path, "open", side_effect=AssertionError):
            complete = dict.fromkeys(upload.CREDENTIAL_KEYS, "env-only")
            self.assertEqual(upload.apply_credentials(self.root, complete), complete)

    def test_missing_file_and_invalid_syntax_are_safe(self):
        self.assertEqual(upload.apply_credentials(self.root, {}), {})
        for text in (
            "R2_ASSETS_ACCESS_KEY_ID='unterminated-secret",
            "R2_ASSETS_ACCESS_KEY_ID=one\nR2_ASSETS_ACCESS_KEY_ID=two",
            "#" * 65537,
        ):
            self.write_env(text)
            with self.assertRaises(manifest.AssetError) as error:
                upload.apply_credentials(self.root, {})
            self.assertNotIn("unterminated-secret", str(error.exception))

    def test_download_and_ci_apply_never_read_asset_credentials(self):
        with patch.object(upload, "apply_credentials", side_effect=AssertionError):
            download.restore(self.root, self.value, fetch=lambda _: self.fail("Unexpected fetch"))
            with patch.dict(os.environ, {"CI": "true"}), self.assertRaises(manifest.AssetError):
                upload.upload(self.root, self.value, apply=True)

    def test_cli_apply_error_does_not_log_credentials(self):
        self.write_env("R2_ASSETS_ACCESS_KEY_ID='synthetic-secret-unterminated")
        errors = io.StringIO()
        with (
            patch.dict(os.environ, {"CI": "false"}, clear=True),
            patch.object(sys, "argv", ["upload.py", "--apply", "--root", str(self.root)]),
            patch.object(upload, "load", return_value=self.value),
            patch.object(upload, "r2_client", side_effect=AssertionError),
            contextlib.redirect_stderr(errors),
        ):
            self.assertEqual(upload.main(), 1)
        self.assertNotIn("synthetic-secret", errors.getvalue())
        self.assertIn("details/credentials suppressed", errors.getvalue())

    def test_asset_dotenv_is_ignored_and_example_is_safe(self):
        ignored = subprocess.check_output(
            ["git", "check-ignore", "assets/.env"], cwd=manifest.REPO, text=True
        )
        self.assertEqual(ignored.strip(), "assets/.env")
        tracked = subprocess.check_output(
            ["git", "ls-files", "--", "assets/.env"], cwd=manifest.REPO, text=True
        )
        self.assertEqual(tracked, "")
        sample = (manifest.REPO / "assets" / ".env.example").read_text(encoding="utf-8")
        self.assertIn("R2_ASSETS_ACCESS_KEY_ID=<access-key-id>", sample)
        self.assertIn("R2_ASSETS_SECRET_ACCESS_KEY=<secret-access-key>", sample)

    def test_conditional_upload_readback_and_exact_rerun_are_immutable(self):
        first = upload.upload(self.root, self.value, apply=True, client_factory=lambda: self.client)
        self.assertEqual(first["uploaded"], 2)
        again = upload.upload(self.root, self.value, apply=True, client_factory=lambda: self.client)
        self.assertEqual(again["existing_verified"], 2)
        self.assertEqual(len(self.client.objects), 2)
        self.assertTrue(all(p["CacheControl"].endswith("immutable") for p in self.client.puts))

    def test_existing_object_conflict_is_rejected_and_never_overwritten(self):
        item = self.value["files"][0]
        self.client.objects[item["object_key"]] = (
            b"bad bytes",
            {"sha256": item["sha256"]},
            item["content_type"],
        )
        with self.assertRaises(manifest.AssetError):
            upload.upload(self.root, self.value, apply=True, client_factory=lambda: self.client)
        self.assertEqual(self.client.objects[item["object_key"]][0], b"bad bytes")

    def test_all_local_files_validated_before_client_creation_or_put(self):
        (self.root / self.value["files"][-1]["local_path"]).write_bytes(b"modified")
        with self.assertRaises(manifest.AssetError):
            upload.upload(
                self.root,
                self.value,
                apply=True,
                client_factory=lambda: self.fail("Client initialized before validation"),
            )
        self.assertEqual(self.client.puts, [])

    def test_ci_apply_and_non_r2_endpoints_are_blocked(self):
        with patch.dict(os.environ, {"CI": "true"}), self.assertRaises(manifest.AssetError):
            upload.upload(
                self.root,
                self.value,
                apply=True,
                client_factory=lambda: self.fail("CI must not create upload client"),
            )
        with self.assertRaises(manifest.AssetError):
            upload.r2_client(
                {
                    "R2_ASSETS_ENDPOINT": "https://evil.invalid",
                    "R2_ASSETS_ACCESS_KEY_ID": "synthetic",
                    "R2_ASSETS_SECRET_ACCESS_KEY": "synthetic",
                }
            )


if __name__ == "__main__":
    unittest.main()

import importlib.util
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location(
    "private_import_cli", ROOT / "scripts/import_questions.py"
)
cli = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cli)


@pytest.mark.parametrize(
    "url",
    [
        "postgresql://db.example.invalid/app",
        "postgresql://127.0.0.1/app?host=db.example.invalid",
        "postgresql://localhost/app?hostaddr=203.0.113.1",
        "postgresql://localhost/app?service=hosted",
        "postgresql://localhost/app?%68ost=db.example.invalid",
        "postgresql://127.0.0.1/app?servicefile=fixture.conf",
    ],
)
def test_remote_hosts_and_libpq_routing_overrides_are_rejected(url):
    with pytest.raises(ValueError):
        cli.LocalImportDatabase(url)


@pytest.mark.parametrize(
    "hostname,address",
    [
        ("localhost", "127.0.0.1"),
        ("127.0.0.1", "127.0.0.1"),
        ("[::1]", "::1"),
    ],
)
def test_local_import_pins_loopback_even_if_libpq_environment_changes(
    hostname, address, monkeypatch
):
    monkeypatch.setenv("PGHOSTADDR", "203.0.113.1")
    db = cli.LocalImportDatabase(f"postgresql://{hostname}/app")
    assert db.hostaddr == address
    calls = []

    def unavailable(*args, **kwargs):
        calls.append(kwargs)
        raise RuntimeError("Fixture-only connection sentinel")

    monkeypatch.setattr(cli, "connect", unavailable)
    with pytest.raises(RuntimeError, match="Fixture-only"):
        with db.transaction("00000000-0000-4000-8000-000000000001"):
            pass
    assert calls[0]["hostaddr"] == address


def test_default_dry_run_never_connects_even_with_hosted_env(monkeypatch, capsys):
    from types import SimpleNamespace

    monkeypatch.setenv("ITERPREP_IMPORT_DATABASE_URL", "postgresql://hosted.example.invalid/db")
    monkeypatch.setattr(cli.sys, "argv", ["import_questions.py", "fixture-manifest.json"])
    monkeypatch.setattr(
        cli,
        "load_bundle",
        lambda path: (
            {
                "version": "0.3.2",
                "package_version": "0.3.2",
                "schema_version": 1,
                "source_format": "external_ai_candidate_json_v1",
                "sha256": "a" * 64,
            },
            [SimpleNamespace(question_family_id="fixture", model_fields_set=set())],
            [],
        ),
    )

    def prohibited(*args, **kwargs):
        raise AssertionError("File dry-run must not construct a DB connection")

    monkeypatch.setattr(cli, "LocalImportDatabase", prohibited)
    assert cli.main() == 0
    import json

    report = json.loads(capsys.readouterr().out)
    assert not report["database_checked"] and not report["applied"]
    assert report["content_version_missing"] == 1


def test_cli_preview_and_write_are_mutually_exclusive(monkeypatch):
    monkeypatch.setattr(
        cli.sys, "argv", ["import_questions.py", "fixture.json", "--database-check", "--apply"]
    )
    with pytest.raises(SystemExit) as error:
        cli.main()
    assert error.value.code == 2

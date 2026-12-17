"""Development tooling must never accept a hosted or unrelated database target."""

import importlib.util
import json
from pathlib import Path
from urllib.parse import urlencode

import pytest

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("m1_runtime", ROOT / "scripts/dev/m1_runtime.py")
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)


def fixture_config(tmp_path, monkeypatch):
    monkeypatch.setattr(runtime, "OUT", tmp_path)
    settings = {}
    for key, login in [
        ("database_url", "tn_identity_api"),
        ("learning_database_url", "tn_learning_api"),
        ("content_database_url", "tn_content_api"),
    ]:
        query = urlencode({"sslmode": "verify-full", "sslrootcert": str(tmp_path / "certs/ca.pem")})
        settings[key] = f"postgresql://{login}:fixture@127.0.0.1:55441/iterprep_m1?{query}"
    return dict(host="127.0.0.1", port=55441, dbname="iterprep_m1", settings=settings)


def write_config(tmp_path, value):
    (tmp_path / "private").mkdir(exist_ok=True)
    (tmp_path / "private/runtime.json").write_text(json.dumps(value), encoding="utf8")


def test_only_isolated_module_targets_are_accepted(tmp_path, monkeypatch):
    value = fixture_config(tmp_path, monkeypatch)
    write_config(tmp_path, value)
    assert runtime.config() == value


@pytest.mark.parametrize(
    "replacement",
    [
        ("127.0.0.1", "db.example.invalid"),
        ("55441", "5432"),
        ("/iterprep_m1?", "/postgres?"),
        ("tn_learning_api", "postgres"),
        ("verify-full", "disable"),
        ("sslrootcert", "ignored"),
    ],
)
def test_module_settings_cannot_redirect_to_another_database(tmp_path, monkeypatch, replacement):
    value = fixture_config(tmp_path, monkeypatch)
    value["settings"]["learning_database_url"] = value["settings"]["learning_database_url"].replace(
        *replacement
    )
    write_config(tmp_path, value)
    with pytest.raises(ValueError, match="non-M1 module"):
        runtime.config()


def test_initialization_never_resets_retained_data(tmp_path, monkeypatch):
    write_config(tmp_path, fixture_config(tmp_path, monkeypatch))
    monkeypatch.setattr(runtime, "docker", lambda *a: pytest.fail("Docker invoked"))
    with pytest.raises(ValueError, match="retained data is not reset"):
        runtime.initialize()

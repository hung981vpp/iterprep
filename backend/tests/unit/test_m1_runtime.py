"""Development tooling must never accept a hosted or unrelated database target."""

import importlib.util
import json
import os
import subprocess
import sys
import textwrap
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


def test_shell_and_dotenv_cannot_enable_cloud_modules_or_provider_keys(tmp_path, monkeypatch):
    value = fixture_config(tmp_path, monkeypatch)
    write_config(tmp_path, value)
    monkeypatch.chdir(tmp_path)
    monkeypatch.setenv("ASSESSMENT_DATABASE_URL", "cloud-must-never-be-loaded")
    monkeypatch.setenv("SUPABASE_SERVICE_ROLE_KEY", "not-a-real-key")
    monkeypatch.setenv("OPENAI_API_KEY", "not-a-real-key")
    (tmp_path / ".env").write_text("RAG_DATABASE_URL=cloud-must-never-be-loaded\n")
    settings = runtime.development_settings()
    assert settings.database_url.get_secret_value() == value["settings"]["database_url"]
    for name in (
        "assessment_database_url",
        "rag_database_url",
        "supabase_service_role_key",
        "openai_api_key",
    ):
        assert getattr(settings, name).get_secret_value() == ""


def test_config_cannot_enable_unrelated_module(tmp_path, monkeypatch):
    value = fixture_config(tmp_path, monkeypatch)
    value["settings"]["assessment_database_url"] = "unrelated"
    write_config(tmp_path, value)
    with pytest.raises(ValueError, match="outside M1 scope"):
        runtime.development_settings()


@pytest.mark.parametrize("ambient_source", ["environment", "dotenv", "both"])
def test_serve_starts_in_a_fresh_process_with_unrelated_invalid_settings(
    tmp_path, monkeypatch, ambient_source
):
    value = fixture_config(tmp_path, monkeypatch)
    value["settings"]["supabase_url"] = "https://m1-auth.example.test"
    write_config(tmp_path, value)
    certs = tmp_path / "certs"
    certs.mkdir()
    (certs / "ca.pem").write_bytes(
        (ROOT / "backend/app/core/certs/supabase-prod-ca-2021.crt").read_bytes()
    )
    poison = {
        "SUPABASE_URL": "not-an-https-origin",
        "DATABASE_URL": "outside-m1-invalid-database",
        "ASSESSMENT_DATABASE_URL": "outside-m1-invalid-assessment",
        "RAG_DATABASE_URL": "outside-m1-invalid-rag",
        "OPERATIONS_DATABASE_URL": "outside-m1-invalid-operations",
        "OPENAI_API_KEY": "SYNTHETIC_UNRELATED_KEY_MUST_NOT_BE_USED",
        "CORS_ORIGINS": "not-json",
    }
    env = {
        key: os.environ[key]
        for key in ("PATH", "PATHEXT", "SystemRoot", "SYSTEMROOT", "WINDIR", "TEMP", "TMP")
        if key in os.environ
    }
    env["PYTHONUTF8"] = "1"
    if ambient_source in ("environment", "both"):
        env.update(poison)
    if ambient_source in ("dotenv", "both"):
        (tmp_path / ".env").write_text(
            "\n".join(f"{key}={v}" for key, v in poison.items()), encoding="utf-8"
        )
    code = textwrap.dedent(
        """
        import importlib.util
        import socket
        import sys
        from pathlib import Path

        script, output = map(Path, sys.argv[1:])
        spec = importlib.util.spec_from_file_location("m1_startup_regression", script)
        runtime = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(runtime)
        runtime.OUT = output

        # Windows asyncio creates a loopback socket pair during lifespan startup.
        # Permit that OS mechanism while rejecting database and external sockets.
        original_connect = socket.socket.connect
        original_connect_ex = socket.socket.connect_ex

        def check_destination(address):
            assert isinstance(address, tuple)
            assert address[0] in ("127.0.0.1", "::1")
            assert address[1] != runtime.PORT

        def guarded_connect(sock, address):
            check_destination(address)
            return original_connect(sock, address)

        def guarded_connect_ex(sock, address):
            check_destination(address)
            return original_connect_ex(sock, address)

        socket.socket.connect = guarded_connect
        socket.socket.connect_ex = guarded_connect_ex
        import uvicorn
        from fastapi.testclient import TestClient

        calls = []
        def verify_startup(app, **options):
            calls.append(options)
            assert app.title == "IterPrep API"
            assert app.state.token_verifier.issuer == "https://m1-auth.example.test/auth/v1"
            assert app.state.account_repository is not None
            assert app.state.career_repository is not None
            assert app.state.content_repository is not None
            assert app.state.assessment_service is None
            assert app.state.ai_service is None
            assert app.state.rag_service is None
            assert app.state.rag_index_storage is None
            assert app.state.provider_resolver.legacy is None
            with TestClient(app) as client:
                assert client.get("/health").status_code == 200
                assert client.get("/v1/me").status_code == 401
                assert client.get("/v1/goals").status_code == 401
            assert "app.main" not in sys.modules

        uvicorn.run = verify_startup
        runtime.serve()
        assert calls == [{"host": "127.0.0.1", "port": 8017, "access_log": False}]
        assert not (output / "private/verified-subject.json").exists()
        print("Fresh M1 serve startup and lifespan PASS")
        """
    )
    result = subprocess.run(
        [sys.executable, "-c", code, str(ROOT / "scripts/dev/m1_runtime.py"), str(tmp_path)],
        cwd=tmp_path,
        env=env,
        text=True,
        capture_output=True,
        timeout=45,
        check=False,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "Fresh M1 serve startup and lifespan PASS" in result.stdout
    assert poison["OPENAI_API_KEY"] not in result.stdout + result.stderr

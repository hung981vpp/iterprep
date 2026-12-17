"""The M2 development launcher must retain isolation and production publication guards."""

import importlib.util
import json
import os
import subprocess
import sys
import textwrap
from pathlib import Path
from urllib.parse import urlencode
from uuid import uuid4

import pytest

from app.assessment.configuration import validate_settings
from app.assessment.psychometrics import ENGINE_VERSION

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("m2_runtime", ROOT / "scripts/dev/m2_runtime.py")
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)


def configs(tmp_path, monkeypatch):
    m1, m2 = tmp_path / "m1", tmp_path / "m2"
    monkeypatch.setattr(runtime.m1, "OUT", m1)
    monkeypatch.setattr(runtime, "OUT", m2)
    query = urlencode({"sslmode": "verify-full", "sslrootcert": str(m1 / "certs/ca.pem")})
    settings = {"supabase_url": "https://m2-auth.example.test"}
    for module in ("identity", "learning", "content"):
        key = "database_url" if module == "identity" else module + "_database_url"
        settings[key] = f"postgresql://tn_{module}_api:fixture@127.0.0.1:55441/iterprep_m1?{query}"
    for folder in (m1 / "private", m1 / "certs", m2 / "private"):
        folder.mkdir(parents=True)
    (m1 / "private/runtime.json").write_text(
        json.dumps(
            {
                "host": "127.0.0.1",
                "port": 55441,
                "dbname": "iterprep_m1",
                "settings": settings,
            }
        )
    )
    (m1 / "certs/ca.pem").write_bytes(
        (ROOT / "backend/app/core/certs/supabase-prod-ca-2021.crt").read_bytes()
    )
    value = {
        "assessment_database_url": f"postgresql://tn_assessment_api:fixture@127.0.0.1:55441/iterprep_m1?{query}"
    }
    (m2 / "private/runtime.json").write_text(json.dumps(value))
    return m1, m2, value


def test_synthetic_config_cannot_be_accepted_by_production():
    settings = runtime.assessment_settings(uuid4(), uuid4(), uuid4())
    row = {
        "settings": settings,
        "scale_key": runtime.SCALE,
        "algorithm_version": ENGINE_VERSION,
        "measurement_mode": "EXPLORATORY",
    }
    with pytest.raises(ValueError, match="Test configuration"):
        validate_settings(row)
    policy, _ = validate_settings(row, allow_test=True)
    assert policy.purpose == "TEST"
    assert policy.parameter_kind == "PROVISIONAL"
    assert policy.selection == "GACAT_V1"
    assert policy.stop.max_total == 6


@pytest.mark.parametrize(
    "old,new",
    [
        ("127.0.0.1", "cloud.example.test"),
        ("55441", "5432"),
        ("iterprep_m1", "postgres"),
        ("tn_assessment_api", "postgres"),
        ("verify-full", "require"),
        ("sslrootcert", "unknown"),
    ],
)
def test_assessment_target_cannot_escape_m1(tmp_path, monkeypatch, old, new):
    _, m2, value = configs(tmp_path, monkeypatch)
    value["assessment_database_url"] = value["assessment_database_url"].replace(old, new)
    (m2 / "private/runtime.json").write_text(json.dumps(value))
    with pytest.raises(ValueError, match="non-M2"):
        runtime.development_settings()


def test_setup_preserves_existing_data(tmp_path, monkeypatch):
    configs(tmp_path, monkeypatch)
    monkeypatch.setattr(runtime.m1, "connect", lambda: pytest.fail("Database touched"))
    with pytest.raises(ValueError, match="retained data is not reset"):
        runtime.setup()


def test_fresh_startup_ignores_unrelated_environment_and_dotenv(tmp_path, monkeypatch):
    m1, m2, _ = configs(tmp_path, monkeypatch)
    poison = {
        "CORS_ORIGINS": "invalid-json",
        "SUPABASE_URL": "invalid-origin",
        "RAG_DATABASE_URL": "invalid",
        "ASSESSMENT_DATABASE_URL": "invalid",
        "OPENAI_API_KEY": "SYNTHETIC_AMBIENT_CANARY",
    }
    (tmp_path / ".env").write_text("\n".join(f"{k}={v}" for k, v in poison.items()))
    env = {
        key: os.environ[key]
        for key in ("PATH", "PATHEXT", "SystemRoot", "SYSTEMROOT", "WINDIR", "TEMP", "TMP")
        if key in os.environ
    }
    env.update(poison, PYTHONUTF8="1")
    code = textwrap.dedent("""
        import importlib.util, sys
        from pathlib import Path
        script, m1, m2 = map(Path, sys.argv[1:])
        spec = importlib.util.spec_from_file_location('m2_startup', script)
        runtime = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(runtime)
        runtime.m1.OUT, runtime.OUT = m1, m2
        from fastapi.testclient import TestClient
        app = runtime.create_development_app()
        assert app.state.assessment_service.allow_test_configs is True
        assert app.state.ai_service is None
        assert app.state.rag_service is None
        assert app.state.provider_resolver.legacy is None
        with TestClient(app) as client:
            assert client.get('/health').status_code == 200
            assert client.get('/v1/assessments/current').status_code == 401
        assert 'app.main' not in sys.modules
        print('M2 isolated startup PASS')
    """)
    result = subprocess.run(
        [sys.executable, "-c", code, str(ROOT / "scripts/dev/m2_runtime.py"), str(m1), str(m2)],
        cwd=tmp_path,
        env=env,
        capture_output=True,
        text=True,
        timeout=45,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "M2 isolated startup PASS" in result.stdout
    assert poison["OPENAI_API_KEY"] not in result.stdout + result.stderr

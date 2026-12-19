"""Isolated acceptance tooling, never operational provider or measurement evidence."""

import hashlib
import importlib.util
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


def test_corpus_retrieval_and_citation_guards(tmp_path):
    spec = importlib.util.spec_from_file_location(
        "m3_corpus", ROOT / "research/evaluation/m3_corpus_evaluation.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    output = tmp_path / "corpus"
    result = module.evaluate(output)
    assert (result["sources"], result["chunks"], len(result["queries"])) == (6, 8, 12)
    assert result["no_source_pass"] and result["scope_isolation_pass"]
    assert all(count == 12 for count in result["citation_guards"].values())
    assert 0 <= result["metrics"]["mrr"] <= result["metrics"]["recall_at_3"] <= 1
    raw = (output / "results.json").read_bytes()
    manifest = json.loads((output / "manifest.json").read_bytes())
    assert hashlib.sha256(raw).hexdigest() == manifest["results_sha256"]
    assert result["live_embedding_calls"] == result["live_generation_calls"] == 0


def test_fixture_startup_and_http_plan_ignore_external_configuration(tmp_path):
    # Fresh interpreter and unrelated .env cover the real startup import path.
    (tmp_path / ".env").write_text("CORS_ORIGINS=not-an-int\n")
    env = os.environ | {"CORS_ORIGINS": "not-an-int", "PYTHONUTF8": "1"}
    program = r"""
import json, runpy, sys
from pathlib import Path
from uuid import uuid4
from fastapi.testclient import TestClient
module = runpy.run_path(sys.argv[1])
from app.core.settings import Settings
from pydantic_settings import SettingsError
try:
    Settings()
except SettingsError:
    pass
else:
    raise AssertionError("External configuration must be invalid for this regression")
app = module["create_fixture_app"](Path(sys.argv[2]))
assert "app.main" not in sys.modules
c = json.loads((Path(sys.argv[2]) / "mobile.json").read_text())
headers = {"Authorization": "Bearer " + c["FIXTURE_TOKEN"]}
try:
    with TestClient(app) as client:
        assert client.get("/health").status_code == 200
        denied = client.get("/v1/me", headers={"Authorization":"Bearer real-token"})
        assert denied.status_code == 401
        assert client.get("/v1/me", headers=headers).json()["id"] == c["FIXTURE_USER_ID"]
        url = "/v1/goals/" + c["FIXTURE_GOAL_ID"] + "/learning-readiness"
        readiness = client.get(url, headers=headers).json()
        assert readiness["ready"] is True
        url = "/v1/goals/" + c["FIXTURE_GOAL_ID"] + "/learning-plan-jobs"
        key = {**headers, "Idempotency-Key": str(uuid4())}
        body = {"assessment_id": readiness["assessment_id"]}
        submitted = client.post(url, json=body, headers=key)
        assert submitted.status_code == 202, submitted.text
        replay = client.post(url, json=body, headers=key)
        assert replay.json() == submitted.json()
        status = client.get("/v1/ai/runs/" + submitted.json()["id"], headers=headers)
        assert status.status_code == 200, status.text
        assert status.json()["status"] == "SUCCEEDED", status.text
        assert len((Path(sys.argv[2]) / "worker.jsonl").read_text().splitlines()) == 1
finally:
    app.state.fixture_database.close()
"""
    result = subprocess.run(
        [
            sys.executable,
            "-c",
            program,
            str(ROOT / "scripts/dev/learning_loop_runtime.py"),
            str(tmp_path / "api"),
        ],
        cwd=tmp_path,
        env=env,
        text=True,
        encoding="utf8",
        capture_output=True,
        timeout=120,
    )
    assert result.returncode == 0, result.stdout + result.stderr

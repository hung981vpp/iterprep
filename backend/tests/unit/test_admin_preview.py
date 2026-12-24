"""Local preview never follows a production build output or legacy shared root."""

import importlib.util
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("admin_preview", ROOT / "scripts/preview-admin.py")
preview = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preview)


def test_production_rebuild_does_not_change_local_preview(tmp_path, monkeypatch):
    local = tmp_path / "web-local"
    production = tmp_path / "web-production"
    local.mkdir()
    production.mkdir()
    (local / "index.html").write_text("LOCAL_HTML")
    (local / "main.dart.js").write_text("LOCAL_API")
    (production / "main.dart.js").write_text("PRODUCTION_API")
    (production / "production-only.js").write_text("PRODUCTION_ONLY")
    monkeypatch.setattr(preview, "ROOT", local)
    with TestClient(preview.create_app()) as client:
        assert client.get("/main.dart.js").text == "LOCAL_API"
        (production / "main.dart.js").write_text("NEW_PRODUCTION_API")
        response = client.get("/main.dart.js")
        assert response.text == "LOCAL_API"
        assert response.headers["cache-control"] == "no-cache"
        assert client.get("/auth/callback").text == "LOCAL_HTML"
        assert client.get("/production-only.js").status_code == 404


def test_missing_local_build_does_not_fall_back_to_production(tmp_path, monkeypatch):
    production = tmp_path / "web-production"
    production.mkdir()
    (production / "index.html").write_text("PRODUCTION_HTML")
    monkeypatch.setattr(preview, "ROOT", tmp_path / "web-local")
    with pytest.raises(RuntimeError, match="does not exist"):
        preview.create_app()

from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.main import create_app


def test_process_health_without_external_services():
    with TestClient(create_app(Settings(_env_file=None))) as client:
        response = client.get("/health")
        assert response.status_code == 200
        assert response.json() == {
            "status": "ok",
            "service": "iterprep-api",
            "version": "0.1.0",
        }


def test_unimplemented_business_endpoints_remain_absent():
    with TestClient(create_app(Settings(_env_file=None))) as client:
        assert client.get("/v1/assessments").status_code == 405
        assert client.get("/v1/diagnosis").status_code == 404
        assert client.get("/v1/admin/overview").status_code == 404

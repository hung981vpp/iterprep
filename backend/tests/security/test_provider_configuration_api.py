"""Secret input is never echoed through FastAPI validation or safe Admin projections."""

from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.identity.principal import Principal
from app.main import create_app


@pytest.fixture
def client():
    app = create_app(Settings(_env_file=None))
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(uuid4(), uuid4(), None, None, None)
    )
    with TestClient(app) as c:
        yield c


def test_anonymous_no_configuration_access(client):
    r = client.get("/v1/admin/ai/readiness")
    assert r.status_code == 401
    assert r.headers["cache-control"] == "no-store"


def test_unconfigured_control_plane_is_503_not_fake_success(client):
    r = client.get("/v1/admin/ai/readiness", headers={"Authorization": "Bearer synthetic"})
    assert (
        r.status_code == 503 and r.json()["detail"]["code"] == "configuration_database_unavailable"
    )


@pytest.mark.parametrize(
    "body",
    [{"credential": {"bearer": "SYNTHETIC_SECRET_CANARY"}}, {"unknown": "SYNTHETIC_SECRET_CANARY"}],
)
@pytest.mark.parametrize("path", ["provider-versions", "models/discover"])
def test_validation_never_echoes_secret_input(client, body, path):
    r = client.post(
        f"/v1/admin/ai/{path}",
        json=body,
        headers={"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())},
    )
    assert r.status_code == 422 and "SYNTHETIC_SECRET_CANARY" not in r.text
    assert set(r.json()["detail"]) == {"code", "correlation_id"}


@pytest.mark.parametrize("path", ["provider-versions", "models/discover"])
def test_actual_body_size_bound(client, path):
    r = client.post(
        f"/v1/admin/ai/{path}",
        content=b"x" * 65537,
        headers={"Authorization": "Bearer synthetic", "Content-Type": "application/json"},
    )
    assert r.status_code == 413 and len(r.content) < 300

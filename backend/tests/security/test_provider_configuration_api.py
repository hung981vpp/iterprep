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
@pytest.mark.parametrize(
    "path",
    ["provider-versions", "models/discover", f"provider-versions/{uuid4()}/check-connection"],
)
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


def test_check_and_enable_accepts_empty_input_and_uses_verified_session(client):
    calls = []
    identity, setup_id = str(uuid4()), str(uuid4())

    def setup(user, session, command, **kwargs):
        calls.append((user, session, command, kwargs))
        return dict(
            id=setup_id,
            provider_id=identity,
            status="QUEUED",
            phase="PREPARING",
            result_code=None,
            active_config_id=None,
        )

    client.app.state.provider_configuration_service = SimpleNamespace(connection_setup=setup)
    headers = {"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())}
    path = f"/v1/admin/ai/provider-versions/{identity}/check-and-enable"
    bad = client.post(path, json={"permit_id": "SYNTHETIC_SECRET_CANARY"}, headers=headers)
    assert bad.status_code == 422 and "SYNTHETIC_SECRET_CANARY" not in bad.text and not calls
    good = client.post(path, json={}, headers=headers)
    assert good.status_code == 202 and good.headers["cache-control"] == "no-store"
    assert calls[0][0] is not None and calls[0][1] is not None and calls[0][2] == "START"
    assert good.json()["active_config_id"] is None
    read = client.get(f"/v1/admin/ai/connection-setups/{setup_id}", headers=headers)
    assert read.status_code == 200 and calls[-1][2] == "READ"
    assert "session_id" not in read.text

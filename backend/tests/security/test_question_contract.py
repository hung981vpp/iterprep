import pytest
from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.main import create_app


@pytest.mark.parametrize(
    "method,path",
    [
        ("GET", "/v1/admin/questions"),
        ("POST", "/v1/admin/questions"),
        ("GET", "/v1/admin/questions/00000000-0000-4000-8000-000000000001"),
        ("PUT", "/v1/admin/questions/00000000-0000-4000-8000-000000000001"),
        ("POST", "/v1/admin/questions/00000000-0000-4000-8000-000000000001/clone"),
        ("POST", "/v1/admin/questions/00000000-0000-4000-8000-000000000001/submit"),
        ("POST", "/v1/admin/questions/00000000-0000-4000-8000-000000000001/reviews"),
        ("POST", "/v1/admin/questions/00000000-0000-4000-8000-000000000001/retire"),
    ],
)
def test_every_question_bank_route_requires_authenticated_identity(method, path):
    with TestClient(create_app(Settings(_env_file=None))) as client:
        response = client.request(
            method,
            path,
            json={},
            headers={"Idempotency-Key": "00000000-0000-4000-8000-000000000002"},
        )
        assert response.status_code == 401
        assert "correct_option" not in response.text and "explanation" not in response.text

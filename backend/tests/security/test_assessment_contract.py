from uuid import uuid4

from fastapi.testclient import TestClient

from app.core.settings import Settings
from app.identity.dependencies import get_current_user
from app.identity.principal import Principal
from app.main import create_app


def app():
    return create_app(
        Settings(
            _env_file=None,
            database_url="",
            learning_database_url="",
            content_database_url="",
            assessment_database_url="",
        )
    )


def test_every_assessment_operation_requires_verified_identity():
    with TestClient(app()) as client:
        document = client.get("/openapi.json").json()
        paths = [
            (path, method)
            for path, methods in document["paths"].items()
            if path.startswith("/v1/assessments") or path.endswith("/assessment-readiness")
            for method in methods
        ]
        assert len(paths) == 12  # Original 11 + Phase-9A authenticated comparison route.
        for path, method in paths:
            path = path.replace("{identifier}", str(uuid4())).replace("{goal_id}", str(uuid4()))
            response = client.request(method, path)
            assert response.status_code == 401
            assert response.headers["cache-control"] == "no-store"


def test_service_unconfigured_is_503_and_client_cannot_set_policies():
    application = app()
    application.dependency_overrides[get_current_user] = lambda: Principal(
        uuid4(), uuid4(), None, None, None
    )
    with TestClient(application) as client:
        response = client.get("/v1/assessments/current")
        assert (
            response.status_code == 503
            and response.json()["detail"]["code"] == "assessment_unavailable"
        )
    document = application.openapi()
    fields = document["components"]["schemas"]["AnswerRequest"]["properties"]
    assert set(fields) == {"item_id", "option_id"}
    assert set(document["components"]["schemas"]["StartRequest"]["properties"]) == {
        "goal_id",
        "mode",
    }
    safe = document["components"]["schemas"]["IssuedQuestion"]["properties"]
    assert (
        not {"correct_option", "explanation", "b", "selection_trace", "distractor_tags"}
        & safe.keys()
    )

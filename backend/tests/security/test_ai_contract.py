"""Learner routes never accept provider/lease/budget/measurement policy fields."""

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
            agents_database_url="",
            rag_database_url="",
            openai_api_key="",
            r2_endpoint="",
        )
    )


def test_every_ai_and_source_operation_authenticates():
    application = app()
    with TestClient(application) as client:
        for path, method in (
            ("/v1/ai/runs", "post"),
            ("/v1/ai/runs/" + str(uuid4()), "get"),
            ("/v1/knowledge/sources", "post"),
            ("/v1/knowledge/sources/" + str(uuid4()) + "/activate", "post"),
        ):
            r = client.request(method, path)
            assert r.status_code == 401 and r.headers["cache-control"] == "no-store"


def test_runtime_unconfigured_refuses_and_contract_excludes_internal_fields():
    application = app()
    application.dependency_overrides[get_current_user] = lambda: Principal(
        uuid4(), uuid4(), None, None, None
    )
    with TestClient(application) as client:
        r = client.get("/v1/ai/runs/" + str(uuid4()))
        assert r.status_code == 503 and r.json()["detail"]["code"] == "ai_unavailable"
    schemas = application.openapi()["components"]["schemas"]
    assert set(schemas["JobRequest"]["properties"]) == {
        "goal_id",
        "assessment_id",
        "kind",
        "skill_id",
        "objective",
        "practice_difficulty",
    }
    assert set(schemas["JobDTO"]["properties"]) == {"id", "status", "kind", "error_code", "result"}
    assert schemas["JobRequest"]["additionalProperties"] is False

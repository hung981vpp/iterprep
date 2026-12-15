from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError
from test_ai_contract import app

from app.agents.contracts import JobRequest, ScopedJobRequest
from app.assessment.schemas import ReassessmentStartRequest, StartRequest
from app.identity.dependencies import get_current_user
from app.identity.principal import Principal
from app.learning.contracts import MaterializeRequest, PracticeAnswer


def test_learning_practice_history_and_adjustment_routes_require_identity():
    a = app()
    identifier = str(uuid4())
    paths = [
        ("get", f"/v1/goals/{identifier}/plans"),
        ("get", f"/v1/goals/{identifier}/learning-readiness"),
        ("get", f"/v1/goals/{identifier}/active-plan"),
        ("get", f"/v1/plans/{identifier}"),
        ("get", f"/v1/ai/runs/{identifier}"),
        ("post", f"/v1/goals/{identifier}/learning-plan-jobs"),
        ("post", f"/v1/plans/{identifier}/reject"),
        ("get", f"/v1/goals/{identifier}/skill-summary"),
        ("get", f"/v1/goals/{identifier}/assessments"),
        ("post", "/v1/plans"),
        ("post", f"/v1/plans/{identifier}/confirm"),
        ("post", f"/v1/plans/{identifier}/adjustments"),
        ("get", f"/v1/goals/{identifier}/learning-progress"),
        ("get", f"/v1/tasks/{identifier}/practice-readiness"),
        ("post", f"/v1/tasks/{identifier}/practice-generations"),
        ("post", f"/v1/tasks/{identifier}/complete"),
        ("get", f"/v1/practice-generations/{identifier}"),
        ("get", f"/v1/practice-items/{identifier}"),
        ("get", f"/v1/goals/{identifier}/practice-history"),
        ("post", f"/v1/practice-items/{identifier}/reports"),
        ("post", "/v1/practice-items"),
        ("post", f"/v1/practice-items/{identifier}/answer"),
        ("post", f"/v1/practice-items/{identifier}/hint"),
        ("get", f"/v1/assessments/{identifier}/comparison"),
    ]
    with TestClient(a) as client:
        for method, path in paths:
            assert client.request(method, path).status_code == 401


def test_unconfigured_learning_returns_explicit_503():
    a = app()
    a.dependency_overrides[get_current_user] = lambda: Principal(uuid4(), uuid4(), None, None, None)
    with TestClient(a) as client:
        assert client.get("/v1/plans/" + str(uuid4())).status_code == 503


@pytest.mark.parametrize(
    "extra", ["is_correct", "theta", "completed_count", "accuracy", "skill_id", "posterior"]
)
def test_client_cannot_forge_practice_score_or_progress(extra):
    with pytest.raises(ValidationError):
        PracticeAnswer.model_validate({"option_id": "A", extra: 1})


def test_public_legacy_contract_and_internal_scopes_remain_separate():
    raw = {
        "goal_id": str(uuid4()),
        "assessment_id": str(uuid4()),
        "kind": "PLAN",
        "objective": "SYNTHETIC",
        "practice_difficulty": "STANDARD",
    }
    with pytest.raises(ValidationError):
        JobRequest.model_validate(raw | {"kind": "ADJUST", "parent_plan_id": str(uuid4())})
    assert (
        ScopedJobRequest.model_validate(
            raw | {"kind": "ADJUST", "parent_plan_id": str(uuid4())}
        ).kind
        == "ADJUST"
    )
    with pytest.raises(ValidationError):
        StartRequest(goal_id=uuid4(), mode="REASSESS")
    with pytest.raises(ValidationError):
        ReassessmentStartRequest(goal_id=uuid4(), mode="REASSESS")
    with pytest.raises(ValidationError):
        MaterializeRequest.model_validate({"ai_run_id": str(uuid4()), "tasks": []})


def test_learning_openapi_exposes_safe_response_contracts():
    schemas = app().openapi()["components"]["schemas"]
    assert "policy_snapshot" not in schemas["PlanView"]["properties"]
    assert set(schemas["PracticeQuestion"]["properties"]) == {
        "stem",
        "code_snippet",
        "options",
        "skill_id",
    }
    assert schemas["PracticeAnswer"]["additionalProperties"] is False


def test_recovery_endpoints_require_identity_and_public_ai_rejects_recovery_scope():
    a = app()
    identifier = str(uuid4())
    with TestClient(a) as client:
        assert client.get(f"/v1/plans/{identifier}/recovery-readiness").status_code == 401
        assert client.post(f"/v1/plans/{identifier}/replacements").status_code == 401
    with pytest.raises(ValidationError):
        JobRequest.model_validate(
            {
                "goal_id": identifier,
                "assessment_id": identifier,
                "kind": "PLAN",
                "objective": "SYNTHETIC",
                "practice_difficulty": "STANDARD",
                "replaces_plan_id": identifier,
            }
        )
    properties = a.openapi()["components"]["schemas"]["CompleteTaskRequest"]["properties"]
    assert set(properties) == {"assessment_id"}

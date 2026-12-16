"""Offline Mobile reassessment fixture validation, never live measurement evidence."""

import json
from pathlib import Path

import pytest
from pydantic import ValidationError

from app.assessment.schemas import ReassessmentStartRequest, Session, StartRequest
from app.learning.contracts import CompleteTaskRequest, PlanView


def test_learner_reassessment_fixture_uses_existing_backend_contracts():
    path = Path(__file__).resolve().parents[3] / "mobile/test/fixtures/reassessment_contract.json"
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["label"] == "SYNTHETIC_CLIENT_CONTRACT_ONLY"
    plan = PlanView.model_validate(raw["plan"])
    active = Session.model_validate(raw["active"])
    completed = Session.model_validate(raw["completed"])
    task = next(t for t in plan.tasks if t.task_type == "REASSESS")
    comparison = raw["comparison"]
    assert active.id == completed.id
    assert active.goal_id == completed.goal_id == plan.goal_id
    assert active.status == "ACTIVE" and not active.result_available
    assert completed.status == "COMPLETED" and completed.result_available
    assert task.reassessment_id is None and task.status == "PENDING"
    assert comparison["assessment_id"] == str(completed.id)
    assert comparison["baseline_id"] == str(plan.assessment_id)
    assert comparison["statistical_significance_claimed"] is False
    assert {s["skill_id"] for s in comparison["skills"]} == {
        str(r.skill_id) for r in completed.results
    }
    assert all(s["evidence_before"] > 0 and s["evidence_after"] > 0 for s in comparison["skills"])
    assert not any(
        key in json.dumps(raw)
        for key in (
            "posterior_weights",
            "likelihood",
            "correct_option",
            "api_key",
            "selection_trace",
        )
    )


def test_reassessment_and_milestone_require_exact_explicit_identity():
    from uuid import uuid4

    goal, baseline, assessment = uuid4(), uuid4(), uuid4()
    start = ReassessmentStartRequest(goal_id=goal, mode="REASSESS", baseline_id=baseline)
    assert start.baseline_id == baseline
    assert CompleteTaskRequest(assessment_id=assessment).assessment_id == assessment
    with pytest.raises(ValidationError):
        ReassessmentStartRequest(goal_id=goal, mode="REASSESS")
    with pytest.raises(ValidationError):
        StartRequest(goal_id=goal, mode="INITIAL", baseline_id=baseline)

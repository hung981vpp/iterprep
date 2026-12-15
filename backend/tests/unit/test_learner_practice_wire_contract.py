"""Synthetic learner practice contracts; not operational AI/readiness evidence."""

import json
from pathlib import Path

from app.learning.contracts import (
    CompleteTaskRequest,
    PlanView,
    PracticeAnswer,
    PracticeRequest,
    PracticeView,
    ReportRequest,
)
from app.learning.router import GenerationRequest


def test_mobile_practice_fixture_matches_existing_safe_backend_dtos():
    path = Path(__file__).resolve().parents[3] / "mobile/test/fixtures/practice_contract.json"
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["label"] == "SYNTHETIC_CLIENT_CONTRACT_ONLY"
    plan = PlanView.model_validate(raw["plan"])
    issued = PracticeView.model_validate(raw["issued"])
    answered = PracticeView.model_validate(raw["answered"])
    task = next(t for t in plan.tasks if t.id == issued.task_id)
    assert plan.status == "ACTIVE" and task.task_type == "PRACTICE"
    assert issued.goal_id == answered.goal_id == plan.goal_id
    assert issued.mode == answered.mode == "PRACTICE"
    assert issued.status == "ISSUED" and issued.feedback is None
    assert answered.status == "ANSWERED" and answered.feedback.ability_updated is False
    assert issued.question.skill_id == task.skill_id
    choices = {choice.id for choice in issued.question.options}
    assert len(choices) == len(issued.question.options)
    assert answered.feedback.selected_option in choices
    assert answered.feedback.correct_option in choices
    assert all(s.source_version_id for s in answered.feedback.sources)
    assert raw["generation"]["practice_ready"] is False
    assert raw["generation"]["review_status"] == "DRAFT"
    assert issued.origin == "EXPERT"  # Existing eligible bank item, not an unreviewed AI draft.
    assert raw["hint"]["hint"]["type"] == "SOURCE_EXCERPT"
    assert raw["report"]["practice_item_id"] == str(issued.id)
    assert not any(
        key in json.dumps(raw)
        for key in (
            "likelihood",
            "selection_trace",
            "posterior",
            "policy_snapshot",
            "api_key",
        )
    )

    # Published targets in Goal/Framework are allowed; practice DTOs carry no ability estimates.
    for part in ("issued", "answered", "hint", "report", "generation", "generation_receipt"):
        assert "theta" not in json.dumps(raw[part])


def test_mobile_practice_mutation_bodies_use_existing_strict_contracts():
    from uuid import uuid4

    task_id = uuid4()
    assert PracticeRequest(task_id=task_id).task_id == task_id
    assert PracticeAnswer(option_id="stable-six").option_id == "stable-six"
    assert CompleteTaskRequest.model_validate({}).assessment_id is None
    assert ReportRequest(reason="Source issue").reason == "Source issue"
    for difficulty in ("INTRODUCTORY", "STANDARD", "CHALLENGING"):
        assert GenerationRequest(difficulty=difficulty).difficulty == difficulty

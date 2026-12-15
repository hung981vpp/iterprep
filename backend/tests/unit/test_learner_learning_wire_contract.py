"""Synthetic Flutter fixture uses existing learner-safe DTOs, not live AI evidence."""

import json
from pathlib import Path

from app.agents.contracts import JobDTO, PlanDraft
from app.content.schemas import Goal
from app.learning.contracts import PlanView


def test_learning_ui_fixture_matches_exact_existing_contracts():
    path = Path(__file__).resolve().parents[3] / "mobile/test/fixtures/learning_contract.json"
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["label"] == "SYNTHETIC_CLIENT_CONTRACT_ONLY"
    goal = Goal.model_validate(raw["goal"])
    job = JobDTO.model_validate(raw["job"])
    draft = PlanDraft.model_validate(job.result["draft"])
    plans = [PlanView.model_validate(raw[k]) for k in ("draft", "active")]
    assert job.kind == "PLAN" and job.status == "SUCCEEDED"
    assert job.result["status"] == "DRAFT" and raw["unavailable"]["ready"] is False
    assert plans[0].status == "DRAFT" and plans[1].status == "ACTIVE"
    assert raw["readiness"]["assessment_id"] == str(plans[0].assessment_id)
    assert raw["recovery"]["carry_progress"] is False
    skills = {str(s.id) for s in goal.framework.skills}
    for plan in plans:
        assert plan.goal_id == goal.id and str(plan.ai_run_id) == job.id
        assert plan.usable and plan.unavailable_reason is None
        assert [t.skill_id for t in plan.tasks] == [t.skill_id for t in plans[0].tasks]
        for task in plan.tasks:
            assert str(task.skill_id) in skills
            assert task.completion_criteria and task.content and task.reason
            assert task.sources
            assert task.progress.answered >= task.progress.qualifying_answers
            for source in task.sources:
                assert len(source.text_hash) == 64 and source.locator
    assert {t.skill_id for t in draft.tasks} <= skills
    cited = {s.chunk_id for t in plans[0].tasks for s in t.sources}
    assert all(set(t.source_ids) <= cited for t in draft.tasks)
    assert not any(
        secret in json.dumps(raw)
        for secret in (
            "correct_option",
            "distractor_tags",
            "likelihood",
            "selection_trace",
            "log_weights",
            "raw_context",
            "policy_snapshot",
            "api_key",
        )
    )

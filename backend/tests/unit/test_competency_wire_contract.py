"""Synthetic Mobile read fixture checked against the existing learner contracts."""

import json
from pathlib import Path

from app.assessment.schemas import Session
from app.content.schemas import Framework, Goal


def test_competency_fixture_uses_safe_published_contracts():
    path = Path(__file__).resolve().parents[3] / "mobile/test/fixtures/competency_contract.json"
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["label"] == "SYNTHETIC_CLIENT_CONTRACT_ONLY"
    framework = Framework.model_validate(raw["framework"])
    goal = Goal.model_validate(raw["goal"])
    session = Session.model_validate(raw["result"])
    assert goal.framework == framework and goal.is_current
    assert session.goal_id == goal.id and session.result_available
    assert session.status == "COMPLETED" and session.measurement_mode == "CALIBRATED"
    summary = raw["summary"]
    assert summary["available"] and summary["assessment_id"] == str(session.id)
    definitions = {str(s.id): s for s in framework.skills}
    measured = {str(s.skill_id): s for s in session.results}
    assert len(summary["skills"]) == len(definitions) == len(measured)
    for row in summary["skills"]:
        skill = measured[row["skill_id"]]
        assert row["status"] == skill.status
        assert row["theta_hat"] == skill.theta_hat
        assert row["posterior_sd"] == skill.posterior_sd
        assert row["evidence_count"] == skill.evidence_count
        assert row["target_theta"] == definitions[row["skill_id"]].target_theta
        assert row["scale_key"].startswith("SYNTHETIC")
    assert raw["unavailable"] == {
        "available": False,
        "reason": "measured_evidence_unavailable",
        "skills": [],
    }
    assert not any(
        key in json.dumps(raw)
        for key in (
            "correct_option",
            "distractor_tags",
            "likelihood",
            "selection_trace",
            "log_weights",
        )
    )

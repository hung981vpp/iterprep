"""Existing read contract: publication, withdrawal, ownership and no read mutation."""

import pytest
from learning_fixture import setup_learning
from pg_support import Bridge, Database

from app.learning.service import LearningError


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield setup_learning(db, lambda d, role="tn_assessment": Database(d, role))
    finally:
        db.close()


def test_summary_publication_and_withdrawal_preserve_historical_result(env):
    e = env
    audit_before = e.db.scalar("select count(*) as id from app_private.audit_events")
    summary = e.learning.skill_summary(e.user, e.goal)
    assert summary["available"] is True
    assert summary["assessment_id"] == str(e.assessment)
    assert set(summary) == {"available", "assessment_id", "skills"}
    assert summary["skills"]
    for row in summary["skills"]:
        assert set(row) == {
            "skill_id",
            "theta_hat",
            "posterior_sd",
            "target_theta",
            "evidence_count",
            "status",
            "scale_key",
        }
        assert row["status"] in {"MET", "BELOW"} and row["evidence_count"] > 0
    assert e.db.scalar("select count(*) as id from app_private.audit_events") == audit_before
    e.db.execute(
        "update app_private.question_parameters set retired_at=clock_timestamp() where id=("
        "select ac.parameter_id from app_private.assessment_candidates ac join "
        "app_private.assessment_items i "
        "on i.assessment_id=ac.assessment_id and i.question_version_id=ac.question_version_id "
        "where i.assessment_id=%s and i.state='ANSWERED' limit 1)",
        (e.assessment,),
    )
    assert e.learning.skill_summary(e.user, e.goal) == {
        "available": False,
        "reason": "measured_evidence_unavailable",
        "skills": [],
    }
    # The current profile must respect usability rather than presenting immutable history
    # as current evidence. Withdrawal does not rewrite the measured historical result.
    with e.learning_db.transaction(e.user, read_only=True) as c:
        saved = c.execute(
            "select count(*) as n from app_private.skill_results where assessment_id=%s",
            (e.assessment,),
        ).fetchone()["n"]
    assert saved == len(summary["skills"])


def test_summary_ownership_and_locked_account(env):
    e = env
    with pytest.raises(LearningError, match="goal_not_found"):
        e.learning.skill_summary(e.other, e.goal)
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    with pytest.raises(LearningError, match="forbidden"):
        e.learning.skill_summary(e.user, e.goal)

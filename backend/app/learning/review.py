"""Learning-use evidence and stale-plan recovery; never changes historical measurements."""

from app.assessment.repository import digest
from app.learning.context import ContextError, build_context
from app.learning.contracts import validate_source_pins


def stale_reason(c, user, plan):
    snapshot = plan["policy_snapshot"]
    if not snapshot.get("learning") or digest(
        {k: v for k, v in snapshot.items() if k != "hash"}
    ) != snapshot.get("hash"):
        raise ContextError("plan_snapshot_invalid")
    rows = c.execute(
        "select * from app_private.learning_tasks where plan_id=%s order by position", (plan["id"],)
    ).fetchall()
    definitions = [
        {
            k: str(t[k]) if k == "skill_id" else t[k]
            for k in ("skill_id", "task_type", "title", "reason", "criteria", "source_refs")
        }
        for t in rows
    ]
    if digest({"summary": plan["summary"], "tasks": definitions}) != snapshot["content_hash"]:
        raise ContextError("plan_content_changed")
    if any(
        t["task_type"] == "REASSESS"
        and t["status"] == "COMPLETED"
        and not t["reassessment_evidence"]
        for t in rows
    ):
        return "learning_milestone_evidence_unbound"
    cfg = c.execute(
        "select id,version,settings from app_private.operation_configs where status='ACTIVE'"
    ).fetchone()
    if (
        not cfg
        or str(cfg["id"]) != snapshot["config_id"]
        or cfg["version"] != snapshot["config_version"]
        or cfg["settings"].get("learning_service") != snapshot["learning"]
    ):
        return "plan_policy_changed"
    try:
        validate_source_pins(c, snapshot["sources"])
        live = build_context(c, user, plan["goal_id"], plan["based_on_assessment_id"])
    except ContextError as error:
        if str(error) in {
            "source_withdrawn",
            "assessment_evidence_unavailable",
            "context_scale_mismatch",
            "context_incomplete_evidence",
        }:
            return str(error)
        raise
    run = c.execute(
        "select request_data from app_private.ai_runs where id=%s", (plan["ai_run_id"],)
    ).fetchone()
    ignored = {"learning_progress", "adjustment", "practice_task", "recovery"}
    if not run:
        raise ContextError("plan_ai_provenance_invalid")
    old = run["request_data"]["context"]
    return (
        "plan_evidence_changed"
        if {k: v for k, v in live.items() if k not in ignored}
        != {k: v for k, v in old.items() if k not in ignored}
        else None
    )


def milestone_pin(c, plan_id, assessment_id, *, completed=False):
    pin = c.execute(
        "select app_private.learning_reassessment_pin(%s,%s) as pin", (plan_id, assessment_id)
    ).fetchone()["pin"]
    if pin is None:
        raise ContextError("learning_reassessment_temporal_ineligible")
    if completed:
        task = c.execute(
            "select status,reassessment_evidence from app_private.learning_tasks where id=%s",
            (pin["task_id"],),
        ).fetchone()
        if not task or task["status"] != "COMPLETED" or task["reassessment_evidence"] != pin:
            raise ContextError("learning_reassessment_milestone_required")
    return pin

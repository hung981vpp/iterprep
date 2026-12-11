"""Only published, server-verified evidence enters an AI learning context."""

from app.assessment.repository import digest


class ContextError(Exception):
    pass


def build_context(c, user, goal, assessment):
    if not c.execute("select app_private.ai_assessment_usable(%s) as ok", (assessment,)).fetchone()[
        "ok"
    ]:
        raise ContextError("assessment_evidence_unavailable")
    row = c.execute(
        """select g.id,g.framework_id,f.version as framework_version,f.status,
        f.level,f.technology,f.career_role_id from app_private.learner_goals g
        join app_private.frameworks f on f.id=g.framework_id
        join app_private.assessments a on a.goal_id=g.id
        where g.id=%s and g.user_id=%s and g.is_current and a.id=%s""",
        (goal, user, assessment),
    ).fetchone()
    if not row or row["status"] != "PUBLISHED":
        raise ContextError("context_goal_unavailable")
    scope = c.execute(
        "select scope_snapshot from app_private.assessments where id=%s", (assessment,)
    ).fetchone()["scope_snapshot"]
    if (
        digest({k: v for k, v in scope.items() if k != "measurement_hash"})
        != scope["measurement_hash"]
    ):
        raise ContextError("assessment_snapshot_invalid")
    skills = {}
    for result in c.execute(
        """select r.skill_id,r.theta_hat,r.target_theta,r.posterior_sd,r.evidence_count,
        r.status,r.scale_key,r.diagnosis_snapshot,s.name from app_private.skill_results r
        join app_private.skills s on s.id=r.skill_id where r.assessment_id=%s
        order by r.skill_id""",
        (assessment,),
    ).fetchall():
        key = str(result["skill_id"])
        pin = scope["skills"].get(key)
        if (
            not pin
            or result["scale_key"] != scope["scale_key"]
            or float(result["target_theta"]) != pin["target_theta"]
        ):
            raise ContextError("context_scale_mismatch")
        skills[key] = {
            "name": result["name"],
            "theta": float(result["theta_hat"]),
            "target": float(result["target_theta"]),
            "sd": float(result["posterior_sd"]),
            "gap": max(0.0, float(result["target_theta"]) - float(result["theta_hat"])),
            "weight": pin["weight"],
            "evidence_count": result["evidence_count"],
            "misconceptions": [],
        }
        diagnostic = result["diagnosis_snapshot"].get("knowledge_diagnosis", {})
        skills[key]["misconceptions"] = qualified_context(
            diagnostic, scope.get("knowledge_diagnosis")
        )
    if set(skills) != set(scope["skills"]):
        raise ContextError("context_incomplete_evidence")
    prerequisites = [
        {"skill_id": str(x["skill_id"]), "prerequisite_id": str(x["prerequisite_id"])}
        for x in c.execute(
            "select skill_id,prerequisite_id from "
            "app_private.skill_prerequisites order by skill_id,prerequisite_id"
        ).fetchall()
        if str(x["skill_id"]) in skills
    ]
    progress = {}
    for task in c.execute(
        "select t.skill_id,t.task_type,t.status,t.completed_at from "
        "app_private.learning_tasks t join "
        "app_private.learning_plans p on p.id=t.plan_id where "
        "p.goal_id=%s and p.based_on_assessment_id=%s and "
        "p.status='ACTIVE'",
        (goal, assessment),
    ).fetchall():
        key = str(task["skill_id"])
        if key not in skills or (task["status"] == "COMPLETED") != (
            task["completed_at"] is not None
        ):
            raise ContextError("learning_progress_invalid")
        counts = progress.setdefault(
            key, {"completed_study": 0, "completed_practice": 0, "pending_tasks": 0}
        )
        if task["status"] == "COMPLETED" and task["task_type"] in ("STUDY", "PRACTICE"):
            counts["completed_" + task["task_type"].lower()] += 1
        elif task["status"] in ("PENDING", "IN_PROGRESS"):
            counts["pending_tasks"] += 1
    order = ordered_skills(skills, prerequisites)
    result = {
        "schema_version": 1,
        "framework_id": str(row["framework_id"]),
        "framework_version": row["framework_version"],
        "level": row["level"],
        "technology": row["technology"],
        "career_role_id": str(row["career_role_id"]),
        "assessment_id": str(assessment),
        "assessment_hash": scope["measurement_hash"],
        "skills": skills,
        "prerequisites": prerequisites,
        "skill_order": order,
        "learning_progress": progress,
    }
    return result


def ordered_skills(skills, prerequisites):
    pending = set(skills)
    out = []
    while pending:
        ready = [
            k
            for k in pending
            if not any(
                p["skill_id"] == k and p["prerequisite_id"] in pending for p in prerequisites
            )
        ]
        if not ready:
            raise ContextError("prerequisite_cycle")
        ready.sort(key=lambda k: (-skills[k]["weight"] * skills[k]["gap"], k))
        key = ready[0]
        out.append(key)
        pending.remove(key)
    return out


def provider_context(context):
    # No owner/goal/assessment IDs, raw posterior, answer keys or personal profile.
    result = {
        k: context[k]
        for k in (
            "framework_id",
            "framework_version",
            "level",
            "technology",
            "skills",
            "prerequisites",
            "skill_order",
            "learning_progress",
        )
    }

    if "adjustment" in context:
        adjustment = context["adjustment"]
        result["adjustment"] = {
            "current_plan_summary": adjustment["summary"],
            "current_tasks": [
                {k: t[k] for k in ("skill_id", "task_type", "title", "status")}
                for t in adjustment["tasks"]
            ],
            "comparison_skills": adjustment["comparison"]["skills"],
            "limitations": adjustment["comparison"]["limitations"],
        }
    return result


def qualified_context(summary, pin):
    result = []
    models = pin["bundle"]["models"] if pin else []
    fingerprints = (
        dict(zip(pin["active_model_ids"], pin["fingerprints"], strict=True)) if pin else {}
    )
    for model in summary.get("models", []):
        for h in model.get("hypotheses", []):
            if not (h.get("publication_eligible") is True and h.get("status") == "QUALIFIED"):
                continue
            source = next((m for m in models if m["model_id"] == model["model_id"]), None)
            if (
                not source
                or fingerprints.get(model["model_id"]) != model["model_fingerprint"]
                or source["version"] != model["model_version"]
            ):
                raise ContextError("qualified_diagnosis_pin_invalid")
            hypothesis = next(
                (x for x in source["hypotheses"] if x["hypothesis_id"] == h["hypothesis_id"]), None
            )
            if not hypothesis:
                raise ContextError("qualified_diagnosis_hypothesis_invalid")
            result.append(
                {
                    "hypothesis_id": h["hypothesis_id"],
                    "model_id": model["model_id"],
                    "model_version": model["model_version"],
                    "name": hypothesis["name"],
                    "description": hypothesis["description"],
                }
            )
    return result


def build_job_context(c, user, request):
    """Legacy PLAN/GENERATE context is unchanged; new scopes are explicitly pinned."""
    from app.assessment.comparison import compare
    from app.assessment.repository import AssessmentError
    from app.learning.contracts import validate_source_pins

    context = build_context(c, user, request["goal_id"], request["assessment_id"])
    if request.get("replaces_plan_id"):
        from app.learning.review import stale_reason

        if request["kind"] != "PLAN" or request.get("parent_plan_id") or request.get("task_id"):
            raise ContextError("invalid_recovery_scope")
        parent = c.execute(
            "select * from app_private.learning_plans where id=%s and goal_id=%s "
            "and status='ACTIVE'",
            (request["replaces_plan_id"], request["goal_id"]),
        ).fetchone()
        if not parent:
            raise ContextError("recovery_parent_unavailable")
        reason = stale_reason(c, user, parent)
        if reason is None:
            raise ContextError("plan_recovery_not_required")
        context["learning_progress"] = []
        context["recovery"] = {
            "replaces_plan_id": str(parent["id"]),
            "parent_version": parent["version"],
            "parent_policy_hash": parent["policy_snapshot"]["hash"],
            "reason": reason,
            "carry_progress": False,
        }
    if request["kind"] == "ADJUST":
        parent = c.execute(
            "select * from app_private.learning_plans where id=%s and goal_id=%s and "
            "status='ACTIVE'",
            (request.get("parent_plan_id"), request["goal_id"]),
        ).fetchone()
        if not parent:
            raise ContextError("adjustment_parent_unavailable")
        from app.learning.review import milestone_pin, stale_reason

        if stale_reason(c, user, parent) is not None:
            raise ContextError("plan_recovery_required")
        learning_pin = milestone_pin(c, parent["id"], request["assessment_id"], completed=True)
        try:
            comparison = compare(c, request["assessment_id"])
        except AssessmentError as error:
            raise ContextError(error.code) from None
        if comparison["baseline_id"] != str(parent["based_on_assessment_id"]):
            raise ContextError("adjustment_baseline_mismatch")
        tasks = c.execute(
            "select skill_id,task_type,title,criteria,source_refs,status from "
            "app_private.learning_tasks "
            "where plan_id=%s order by position",
            (parent["id"],),
        ).fetchall()
        for task in tasks:
            validate_source_pins(c, task["source_refs"])
        context["adjustment"] = {
            "parent_plan_id": str(parent["id"]),
            "parent_version": parent["version"],
            "summary": parent["summary"],
            "tasks": [dict(t) | {"skill_id": str(t["skill_id"])} for t in tasks],
            "comparison": comparison,
            "learning_milestone": learning_pin,
        }
    elif request.get("parent_plan_id") is not None:
        raise ContextError("unexpected_parent_plan")
    if request.get("task_id"):
        task = c.execute(
            "select t.*,p.goal_id,p.based_on_assessment_id,p.policy_snapshot from "
            "app_private.learning_tasks t "
            "join app_private.learning_plans p on p.id=t.plan_id where t.id=%s and "
            "p.status='ACTIVE'",
            (request["task_id"],),
        ).fetchone()
        if (
            request["kind"] != "GENERATE"
            or not task
            or str(task["goal_id"]) != request["goal_id"]
            or str(task["based_on_assessment_id"]) != request["assessment_id"]
            or str(task["skill_id"]) != request["skill_id"]
            or task["task_type"] != "PRACTICE"
            or task["status"] not in ("PENDING", "IN_PROGRESS")
        ):
            raise ContextError("practice_task_unavailable")
        if c.execute(
            "select 1 from app_private.learning_tasks where plan_id=%s and position<%s and "
            "status<>'COMPLETED'",
            (task["plan_id"], task["position"]),
        ).fetchone():
            raise ContextError("task_prerequisite_incomplete")
        validate_source_pins(c, task["source_refs"])
        context["practice_task"] = {
            "task_id": str(task["id"]),
            "plan_id": str(task["plan_id"]),
            "criteria_hash": digest(task["criteria"]),
        }
    return context

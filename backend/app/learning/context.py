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
    return {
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

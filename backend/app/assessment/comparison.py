"""Evidence-gated same-scale comparisons; no inference of statistical significance."""

from app.assessment.repository import AssessmentError, digest


def compatible(before, after, *, require_parameters=True):
    for key in ("goal_id", "framework_id", "framework_version", "scale_key", "target_scale_link"):
        if before.get(key) != after.get(key):
            raise AssessmentError("comparison_scope_or_scale_mismatch")
    if (
        before.get("measurement_mode") != "CALIBRATED"
        or after.get("measurement_mode") != "CALIBRATED"
    ):
        raise AssessmentError("comparison_requires_calibrated_evidence")
    if before.get("skills") != after.get("skills"):
        raise AssessmentError("comparison_target_version_mismatch")
    for scope in (before, after):
        if not require_parameters and "parameters" not in scope:
            continue
        if not scope.get("parameters") or any(
            p["kind"] != "CALIBRATED" or p["scale_key"] != scope["scale_key"]
            for p in scope["parameters"].values()
        ):
            raise AssessmentError("comparison_parameter_provenance_invalid")


def snapshot_valid(scope):
    return digest({k: v for k, v in scope.items() if k != "measurement_hash"}) == scope.get(
        "measurement_hash"
    )


def compare(c, identifier):
    after = c.execute("select * from app_private.assessments where id=%s", (identifier,)).fetchone()
    if not after:
        raise AssessmentError("assessment_not_found", 404)
    if after["mode"] != "REASSESS" or not after["baseline_id"]:
        raise AssessmentError("comparison_requires_reassessment")
    before = c.execute(
        "select * from app_private.assessments where id=%s", (after["baseline_id"],)
    ).fetchone()
    if not before or before["goal_id"] != after["goal_id"]:
        raise AssessmentError("baseline_goal_mismatch")
    for row in (before, after):
        if row["status"] != "COMPLETED" or not snapshot_valid(row["scope_snapshot"]):
            raise AssessmentError("comparison_evidence_unavailable")
        if not c.execute(
            "select app_private.ai_assessment_usable(%s) as ok", (row["id"],)
        ).fetchone()["ok"]:
            raise AssessmentError("comparison_evidence_unavailable")
    compatible(before["scope_snapshot"], after["scope_snapshot"])
    if (
        after["scope_snapshot"]["reassessment"]["baseline_measurement_hash"]
        != before["scope_snapshot"]["measurement_hash"]
    ):
        raise AssessmentError("baseline_snapshot_mismatch")
    old = {
        str(r["skill_id"]): r
        for r in c.execute(
            "select * from app_private.skill_results where assessment_id=%s", (before["id"],)
        ).fetchall()
    }
    new = {
        str(r["skill_id"]): r
        for r in c.execute(
            "select * from app_private.skill_results where assessment_id=%s", (after["id"],)
        ).fetchall()
    }
    if set(old) != set(new) or set(new) != set(after["scope_snapshot"]["skills"]):
        raise AssessmentError("comparison_skill_scope_mismatch")
    results = []
    for skill in sorted(new):
        b, a = old[skill], new[skill]
        if b["target_theta"] != a["target_theta"] or any(
            r["theta_hat"] is None
            or r["posterior_sd"] is None
            or r["evidence_count"] <= 0
            or r["status"] not in ("MET", "BELOW")
            for r in (a, b)
        ):
            raise AssessmentError("comparison_evidence_unavailable")
        results.append(
            {
                "skill_id": skill,
                "theta_before": float(b["theta_hat"]),
                "theta_after": float(a["theta_hat"]),
                "sd_before": float(b["posterior_sd"]),
                "sd_after": float(a["posterior_sd"]),
                "delta_theta": float(a["theta_hat"]) - float(b["theta_hat"]),
                "target_theta": float(a["target_theta"]),
                "remaining_gap": max(0.0, float(a["target_theta"]) - float(a["theta_hat"])),
                "status_before": b["status"],
                "status_after": a["status"],
                "evidence_before": b["evidence_count"],
                "evidence_after": a["evidence_count"],
            }
        )
    return {
        "baseline_id": str(before["id"]),
        "assessment_id": str(after["id"]),
        "comparable": True,
        "scale_key": after["scope_snapshot"]["scale_key"],
        "skills": results,
        "statistical_significance_claimed": False,
        "limitations": [
            "Logit differences are estimates with posterior uncertainty, not proof of "
            "significant improvement.",
            "Different item/configuration versions may affect estimates; no percentage "
            "improvement is defined.",
        ],
    }

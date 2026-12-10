"""Offline descriptive JD statistics, not competency/IRT calibration."""

import argparse
import csv
import hashlib
import json
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path


def analyze(source, output):
    def rows(name):
        with (source / name).open(encoding="utf-8-sig", newline="") as f:
            return list(csv.DictReader(f))

    jobs = rows("job_market_clean.csv")
    mapping = rows("job_skill_mapping_v2.csv")
    by_id = {r["jd_id"]: r for r in jobs}
    if len(by_id) != len(jobs):
        raise ValueError("Duplicate JD ID")
    evidence = defaultdict(set)
    for r in mapping:
        if r["jd_id"] not in by_id:
            raise ValueError("Unknown JD reference")
        evidence[(r["jd_id"], r["skill_id"])].add(r["evidence_type"])
    framework = json.loads(
        (source / "competency_framework.research.json").read_text(encoding="utf-8")
    )
    skills = sorted({s["skill_id"] for s in framework["skills"]})
    if {r["skill_id"] for r in mapping} - set(skills):
        raise ValueError("Mapping contains unknown research skills")
    overlap = [
        {"jd_id": j, "skill_id": s}
        for (j, s), types in sorted(evidence.items())
        if {"REQUIRED", "PREFERRED"} <= types
    ]
    has_date = []
    for job in jobs:
        valid = False
        for field in ("posted_date", "posted_date_verified", "application_deadline"):
            value = job.get(field, "")
            try:
                date.fromisoformat(value[:10])
                valid = True
            except ValueError:
                pass
        if valid:
            has_date.append(job["jd_id"])
    output.mkdir(parents=True, exist_ok=True)
    result = []
    for scope in ["ALL", "ELIGIBLE"]:
        chosen = [
            j
            for j in jobs
            if j["eligibility"] != "EXCLUDED" and (scope == "ALL" or j["eligibility"] == "ELIGIBLE")
        ]
        groups = defaultdict(list)
        for j in chosen:
            groups[(j["role"], j["level"])].append(j)
        for (role, level), group in sorted(groups.items()):
            part = []
            for skill in skills:
                required = preferred = responsibility = preferred_only = 0
                for j in group:
                    types = evidence.get((j["jd_id"], skill), set())
                    required += "REQUIRED" in types
                    preferred += "PREFERRED" in types
                    responsibility += "JOB_RESPONSIBILITY" in types
                    preferred_only += "PREFERRED" in types and "REQUIRED" not in types
                part.append(
                    {
                        "scope": scope,
                        "role": role,
                        "level": level,
                        "skill_id": skill,
                        "n_jd": len(group),
                        "required_jd": required,
                        "preferred_jd_raw": preferred,
                        "preferred_only_jd": preferred_only,
                        "responsibility_jd": responsibility,
                        "weight_raw": required + 0.5 * preferred_only,
                    }
                )
            total = sum(r["weight_raw"] for r in part)
            maximum = max(r["weight_raw"] for r in part)
            for r in part:
                r["weight_share_of_sum"] = r["weight_raw"] / total if total else 0
                r["weight_relative_max"] = r["weight_raw"] / maximum if maximum else 0
                r["theta_official"] = ""
                r["status"] = "DRAFT_EVIDENCE_DERIVED_NOT_EXPERT_VALIDATED"
                result.append(r)
    with (output / "skill_weights_evidence_v3.csv").open(
        "w", encoding="utf-8-sig", newline=""
    ) as f:
        writer = csv.DictWriter(f, fieldnames=list(result[0]))
        writer.writeheader()
        writer.writerows(result)
    audit = {
        "source_files_sha256": {
            name: hashlib.sha256((source / name).read_bytes()).hexdigest()
            for name in ["job_market_clean.csv", "job_skill_mapping_v2.csv"]
        },
        "rows": len(jobs),
        "eligibility": dict(Counter(j["eligibility"] for j in jobs)),
        "temporal_class": dict(Counter(j["temporal_class"] for j in jobs)),
        "jd_with_parseable_posted_or_deadline_date": len(has_date),
        "dated_jd_ids": has_date,
        "recent_and_eligible": sum(
            j["eligibility"] == "ELIGIBLE" and j["temporal_class"] == "RECENT_12M" for j in jobs
        ),
        "required_preferred_overlaps": overlap,
        "mapping_rows": len(mapping),
        "statistics_rows": len(result),
        "method": (
            "Per JD/skill, REQUIRED contributes 1; otherwise PREFERRED contributes "
            "0.5; responsibility contributes 0. This is an explicit descriptive "
            "research convention, not a validated competency weight."
        ),
        "limitations": (
            "No URLs re-crawled. Eligibility/date labels inherit research-v0.2; "
            "counts are recomputed from provided files. No theta threshold, expert "
            "rating or IRT parameter is inferred."
        ),
    }
    (output / "jd_audit_v0.3.json").write_text(
        json.dumps(audit, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return audit


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print(json.dumps(analyze(args.source, args.output), ensure_ascii=False, indent=2))

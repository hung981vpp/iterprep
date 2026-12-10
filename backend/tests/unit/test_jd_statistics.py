import csv
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location(
    "jd_analysis", ROOT / "research/tools/analyze_jd_v03.py"
)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def test_required_precedes_preferred_and_zero_evidence_skills_remain(tmp_path):
    source = tmp_path / "input"
    source.mkdir()
    jobs = [
        {
            "jd_id": "fixture-1",
            "role": "Frontend",
            "level": "Fresher",
            "eligibility": "ELIGIBLE",
            "temporal_class": "UNKNOWN_DATE",
            "posted_date": "",
            "posted_date_verified": "",
            "application_deadline": "",
            "collected_date": "2026-12-10",
        },
        {
            "jd_id": "fixture-2",
            "role": "Frontend",
            "level": "Fresher",
            "eligibility": "ELIGIBLE",
            "temporal_class": "UNKNOWN_DATE",
            "posted_date": "",
            "posted_date_verified": "",
            "application_deadline": "",
            "collected_date": "2026-12-10",
        },
    ]
    mapping = [
        {"jd_id": "fixture-1", "skill_id": "REACT", "evidence_type": "REQUIRED"},
        {"jd_id": "fixture-1", "skill_id": "REACT", "evidence_type": "PREFERRED"},
        {"jd_id": "fixture-2", "skill_id": "REACT", "evidence_type": "PREFERRED"},
    ]
    for name, rows in [("job_market_clean.csv", jobs), ("job_skill_mapping_v2.csv", mapping)]:
        with (source / name).open("w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
    (source / "competency_framework.research.json").write_text(
        json.dumps({"skills": [{"skill_id": "REACT"}, {"skill_id": "HTTP"}]})
    )
    audit = module.analyze(source, tmp_path / "out")
    assert audit["jd_with_parseable_posted_or_deadline_date"] == 0
    with (tmp_path / "out/skill_weights_evidence_v3.csv").open(encoding="utf-8-sig") as f:
        rows = list(csv.DictReader(f))
    react = next(r for r in rows if r["scope"] == "ALL" and r["skill_id"] == "REACT")
    assert float(react["weight_raw"]) == 1.5 and react["preferred_only_jd"] == "1"
    assert any(r["skill_id"] == "HTTP" and float(r["weight_raw"]) == 0 for r in rows)
    assert all(r["theta_official"] == "" for r in rows)

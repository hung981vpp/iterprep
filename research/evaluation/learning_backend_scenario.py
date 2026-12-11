"""Reproducible SYNTHETIC/FAKE_PROVIDER backend loop, never a live quality evaluation."""

import argparse
import hashlib
import importlib.metadata
import json
import subprocess
import sys
import time
from pathlib import Path
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "backend"), str(ROOT / "backend/tests/integration")]
from learning_fixture import confirmed_plan, generated_practice, plan_output, setup_learning  # noqa:E402
from pg_support import Bridge, Database  # noqa:E402


def run_scenario():
    db = Bridge()
    try:
        e = setup_learning(db, lambda d, role="tn_assessment": Database(d, role))
        initial = db.execute(
            "select * from app_private.assessment_skill_states where assessment_id=%s "
            "order by skill_id",
            (e.assessment,),
        ).fetchall()
        plan = confirmed_plan(e)
        e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
        job, task = generated_practice(e, plan)
        item = e.learning.practice.issue(e.user, task["id"], uuid4())
        assert item["feedback"] is None and "correct_option" not in json.dumps(item)
        key = uuid4()
        answered = e.learning.practice.answer(e.user, item["id"], "A", key)
        assert e.learning.practice.answer(e.user, item["id"], "A", key) == answered
        assert (
            db.execute(
                "select * from app_private.assessment_skill_states where "
                "assessment_id=%s order by skill_id",
                (e.assessment,),
            ).fetchall()
            == initial
        )
        reassess = e.service.start(e.user, e.goal, uuid4(), "REASSESS", e.assessment)
        for _ in range(2):
            reassess = e.service.answer(
                e.user, reassess.id, reassess.current_item.item_id, "A", uuid4()
            )
        comparison = e.service.comparison(e.user, reassess.id)
        e.learning.complete_task(e.user, plan["tasks"][-1]["id"], uuid4())
        e.provider.outputs = [plan_output(e)]
        adjustment = e.learning.request_adjustment(e.user, plan["id"], reassess.id, uuid4())
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        draft = e.learning.materialize(e.user, adjustment.id, uuid4())
        assert e.learning.active(e.user, e.goal)["id"] == plan["id"]
        new = e.learning.transition(e.user, draft["id"], "confirm", uuid4())
        assert e.learning.get(e.user, plan["id"])["status"] == "SUPERSEDED"
        assert new["tasks"][1]["progress"]["answered"] == 1
        all_exposures = db.execute(
            "select kind,count(*) as n from app_private.question_exposures where "
            "user_id=%s group by kind",
            (e.user,),
        ).fetchall()
        states = {r["kind"]: r["n"] for r in all_exposures}
        before = {
            str(r["family_key"])
            for r in db.execute(
                "select family_key from app_private.question_exposures where user_id=%s "
                "and context_id in (select id from app_private.assessment_items where "
                "assessment_id=%s)",
                (e.user, e.assessment),
            ).fetchall()
        }
        after = {
            str(r["family_key"])
            for r in db.execute(
                "select family_key from app_private.assessment_candidates where assessment_id=%s",
                (reassess.id,),
            ).fetchall()
        }
        assert before.isdisjoint(after)
        skills = []
        for skill_id in map(str, e.skills):
            record = next(r for r in comparison["skills"] if r["skill_id"] == skill_id)
            skills.append({k: v for k, v in record.items() if k != "skill_id"})
        return {
            "label": "SYNTHETIC/FAKE_PROVIDER/ISOLATED_TEST_DB",
            "schema_version": 1,
            "scenario": "Goal -> INITIAL -> PLAN DRAFT -> confirm -> STUDY -> GENERATE "
            "-> fixture expert release -> PRACTICE -> REASSESS -> compare -> ADJUST "
            "DRAFT -> confirm revision",
            "initial_posterior_unchanged_by_study_practice": True,
            "question_origin": "AI",
            "review": "EXPLICIT_SYNTHETIC_EXPERT_FIXTURE_NOT_REAL_VALIDATION",
            "draft_not_directly_issued": True,
            "practice": {
                "answered": 1,
                "is_correct": answered["feedback"]["is_correct"],
                "replay_identical": True,
                "ability_updated": False,
            },
            "comparison": {
                "comparable": True,
                "statistical_significance_claimed": False,
                "skills": skills,
            },
            "families_independent": True,
            "exposure_counts": states,
            "plan_statuses": [e.learning.get(e.user, plan["id"])["status"], new["status"]],
            "carried_task_statuses": [t["status"] for t in new["tasks"][:2]],
            "plan_versions": len(e.learning.history(e.user, e.goal)),
            "usage": {
                "fake_generation_calls": sum(c["operation"] == "generate" for c in e.provider.calls)
            },
            "live_openai": "NOT_RUN",
            "live_r2": "NOT_RUN",
            "participant_data": False,
        }
    finally:
        db.close()


def execute(output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=False)
    started = time.perf_counter()
    result = run_scenario()
    seconds = time.perf_counter() - started
    payload = (json.dumps(result, sort_keys=True, indent=2, allow_nan=False) + "\n").encode()
    (output / "deterministic-results.json").write_bytes(payload)
    timing = (
        json.dumps({"label": "ENVIRONMENT_DEPENDENT", "seconds": seconds}, indent=2) + "\n"
    ).encode()
    (output / "timing.json").write_bytes(timing)
    source_paths = list((ROOT / "backend/app").rglob("*.py")) + list(
        (ROOT / "supabase/migrations").glob("*.sql")
    )
    source_paths += [
        ROOT / "backend/tests/integration" / n
        for n in ["learning_fixture.py", "ai_fixture.py", "assessment_fixture.py", "pg_support.py"]
    ]
    source_paths += [Path(__file__).resolve(), ROOT / "supabase/checks/backend-bridge.mjs"]
    manifest = {
        "label": "SYNTHETIC/FAKE_PROVIDER",
        "live_openai": "NOT_RUN",
        "live_r2": "NOT_RUN",
        "commit_sha": subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
        ).strip(),
        "working_tree_dirty": bool(
            subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT)
        ),
        "source_hashes": {
            p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(source_paths)
        },
        "versions": {
            name: importlib.metadata.version(name)
            for name in ("pydantic", "langgraph", "openai", "psycopg")
        },
        "artifacts": {
            p.name: {
                "sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
                "bytes": p.stat().st_size,
            }
            for p in [output / "deterministic-results.json", output / "timing.json"]
        },
    }
    (output / "manifest.json").write_bytes(
        (json.dumps(manifest, sort_keys=True, indent=2) + "\n").encode()
    )
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    print(json.dumps(execute(args.output), indent=2))

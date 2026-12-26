"""Read-only packet for the existing Backend Python/Fresher research bank; no answer keys."""

import argparse
import json
import sys
from pathlib import Path
from urllib.parse import urlsplit
from uuid import UUID

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))
from app.core.database import ModuleDatabase
from app.core.settings import Settings


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--actor-file", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    assert not args.output.exists(), "Do not overwrite an existing review packet"
    actor = UUID(json.loads(args.actor_file.read_text(encoding="utf-8"))["actor"])
    cfg = Settings(_env_file=ROOT / "backend/.env")
    dsn = cfg.content_database_url.get_secret_value()
    parsed = urlsplit(dsn)
    assert parsed.username == "tn_content_api.yfckoueypahwxajjhqmb"
    db = ModuleDatabase(dsn, role="tn_content", max_size=1)
    db.open()
    try:
        with db.transaction(actor, read_only=True) as c:
            assert c.execute(
                "select app_private.has_app_role('expert') allowed"
            ).fetchone()["allowed"]
            frame = c.execute("""select f.id,f.version,f.revision from app_private.frameworks f
                join app_private.career_roles r on r.id=f.career_role_id
                where r.code='backend_developer' and f.technology='python' and f.level='FRESHER'
                and f.status='DRAFT' order by version desc limit 1""").fetchone()
            assert frame, "Existing research framework required"
            skills = c.execute(
                """select fs.skill_id,s.name,fs.target_theta from
                app_private.framework_skills fs join app_private.skills s on s.id=fs.skill_id
                where fs.framework_id=%s order by fs.skill_id""",
                (frame["id"],),
            ).fetchall()
            assert len(skills) == 6 and all(s["target_theta"] is None for s in skills)
            questions = c.execute(
                """select distinct on (family_key) id,family_key,skill_id,
                content_hash,version,revision from app_private.question_versions
                where skill_id=any(%s) and level='FRESHER' and 'python'=any(technologies)
                and review_status='APPROVED' and validation_status='VALID'
                and data_scope='RESEARCH' and retired_at is null
                order by family_key,version desc,revision desc,id""",
                ([s["skill_id"] for s in skills],),
            ).fetchall()
            coverage = {
                str(s["skill_id"]): sum(
                    q["skill_id"] == s["skill_id"] for q in questions
                )
                for s in skills
            }
            assert all(n >= 2 for n in coverage.values()), (
                "Two independent questions per skill required"
            )
        packet = {
            "status": "PREPARED_NOT_RELEASED",
            "framework": frame,
            "created_by": actor,
            "per_skill": 2,
            "session_questions": 12,
            "session_seconds": 3600,
            "question_ids": [q["id"] for q in questions],
            "question_pins": questions,
            "coverage": coverage,
            "skill_names": {str(s["skill_id"]): s["name"] for s in skills},
            "creates_parameters": False,
            "publishes_framework": False,
            "reports": "Raw correct/answered counts only; no theta or ability classification",
        }
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(
            json.dumps(packet, default=str, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(
            json.dumps(
                {
                    "status": packet["status"],
                    "skills": 6,
                    "independent_questions": len(questions),
                    "session_questions": 12,
                    "database_writes": 0,
                }
            )
        )
    finally:
        db.close()


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # noqa: BLE001 -- Never log secret-bearing connection exceptions.
        print(
            json.dumps(
                {
                    "status": "STOP",
                    "error_class": type(error).__name__,
                    "sqlstate": getattr(error.__cause__ or error, "sqlstate", None),
                }
            )
        )
        raise SystemExit(1)

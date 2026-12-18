"""Synthetic M2 assessment on the retained, TLS-verified M1 development database.

This launcher is development-only. Production keeps rejecting TEST policies.
No Cloud database, real question bank, AI provider or calibration is used.
"""

import argparse
import datetime as dt
import hashlib
import json
import secrets
import sys
from pathlib import Path
from urllib.parse import parse_qs, quote, urlencode, urlsplit
from uuid import NAMESPACE_URL, UUID, uuid5

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from scripts.dev import m1_runtime as m1  # noqa: E402

OUT = ROOT / "tmp/m2-development"
SCALE = "SYNTHETIC-M2-SQL-v1"
LABEL = "SYNTHETIC / DEV ONLY; software acceptance, uncalibrated"
QUESTIONS = (
    ("SELECT 2 + 3 trả về giá trị nào?", ("5", "6", "4"), -2.0),
    (
        "Mệnh đề nào lọc từng hàng trước GROUP BY?",
        ("WHERE", "HAVING", "ORDER BY"),
        -1.5,
    ),
    ("COUNT(*) trên tập rỗng trả về gì?", ("0", "NULL", "1"), -1.0),
    ("Cách kiểm tra giá trị NULL trong SQL?", ("IS NULL", "= NULL", "== NULL"), -0.5),
    (
        "Từ khóa nào loại hàng kết quả trùng nhau?",
        ("DISTINCT", "SEPARATE", "UNIQUE JOIN"),
        0.0,
    ),
    ("Mệnh đề nào sắp xếp kết quả?", ("ORDER BY", "GROUP BY", "WHERE"), 0.5),
    (
        "COUNT(column) xử lý NULL thế nào?",
        ("Bỏ qua NULL", "Đếm cả NULL", "Luôn báo lỗi"),
        1.0,
    ),
    (
        "INNER JOIN giữ những hàng nào?",
        ("Hàng khớp điều kiện", "Mọi hàng bên trái", "Chỉ hàng không khớp"),
        1.5,
    ),
    (
        "LEFT JOIN giữ đầy đủ hàng từ đâu?",
        ("Bảng trái", "Bảng phải", "Cả hai bảng"),
        2.0,
    ),
    ("HAVING dùng để lọc gì?", ("Nhóm sau GROUP BY", "Tên bảng", "Tên schema"), 0.75),
    (
        "ROLLBACK làm gì với transaction chưa commit?",
        ("Hủy thay đổi", "Lưu thay đổi", "Xóa database"),
        -0.75,
    ),
    (
        "FOREIGN KEY chủ yếu bảo đảm gì?",
        ("Toàn vẹn tham chiếu", "Thứ tự hàng", "Mọi cột khác NULL"),
        1.25,
    ),
)


def development_settings():
    """Allow only the explicit assessment login on M1's exact loopback target."""
    base = m1.development_settings()
    value = json.loads((OUT / "private/runtime.json").read_text(encoding="utf8"))
    if set(value) != {"assessment_database_url"}:
        raise ValueError("Refuse settings outside M2 scope")
    parsed = urlsplit(value["assessment_database_url"])
    if (
        parsed.scheme != "postgresql"
        or parsed.hostname != "127.0.0.1"
        or parsed.port != m1.PORT
        or parsed.path != "/iterprep_m1"
        or parsed.username != "tn_assessment_api"
        or parsed.fragment
        or parse_qs(parsed.query)
        != {"sslmode": ["verify-full"], "sslrootcert": [str(m1.OUT / "certs/ca.pem")]}
    ):
        raise ValueError("Refuse non-M2 assessment database target")
    settings = base.model_dump()
    settings.update(value)
    settings["app_name"] = "IterPrep M2 SYNTHETIC development"
    return type(base)(_env_file=None, **settings)


def assessment_settings(framework, skill, expert):
    import numpy as np

    from app.assessment.psychometrics import (
        ENGINE_VERSION,
        EAPConfig,
        build_grid,
        initialize,
    )
    from research.simulation.gacat_synthetic import policy

    engine = EAPConfig(scale_key=SCALE)
    selection = policy(skills=(str(skill),), targets={str(skill): 4}, framework=str(framework))
    return {
        "method": "Rasch-EAP",
        "grid": build_grid(engine).tolist(),
        "prior": np.exp(initialize(engine).log_weights).tolist(),
        "thresholds": {},
        "weights": {str(skill): 1.0},
        "exclusions": {},
        "policy_version": "SYNTHETIC-M2-v1",
        "min_items": 4,
        "max_items": 6,
        "approved_by": str(expert),
        "framework_scale_links": [
            {
                "framework_id": str(framework),
                "framework_version": 1,
                "link_version": 1,
                "scale_key": SCALE,
                "evidence_ref": LABEL,
            }
        ],
        "assessment_service": {
            "schema_version": 1,
            "purpose": "TEST",
            "evidence_ref": LABEL,
            "engine_version": ENGINE_VERSION,
            "eap": engine.__dict__,
            "boundary": {
                "version": "SYNTHETIC-M2-boundary-v1",
                "accepted": True,
                "evidence_ref": LABEL,
                "edge_band": 0.25,
                "mass_threshold": 0.25,
                "distance_threshold": 0.1,
                "credible_level": 0.95,
                "sticky": True,
            },
            "stop": {"min_total": 4, "max_total": 6, "min_per_skill": 4, "max_sd": 0.1},
            "selection": "GACAT_V1",
            "adaptive_selection": selection.model_dump(mode="json"),
            "family_policy": "UNSEEN_EVER",
            "parameter_kind": "PROVISIONAL",
            "session_seconds": 7200,
            "item_seconds": 1800,
        },
    }


def setup():
    from psycopg import sql
    from psycopg.types.json import Jsonb

    from app.assessment.psychometrics import ENGINE_VERSION

    if (OUT / "private/runtime.json").exists():
        raise ValueError("M2 already initialized; retained data is not reset")
    # Validate M1's complete module target allowlist before any database write.
    m1.development_settings()
    subject = UUID(json.loads((m1.OUT / "private/verified-subject.json").read_text())["subject"])
    expert = uuid5(NAMESPACE_URL, "iterprep/m1/local-catalog-author")
    password = secrets.token_urlsafe(32)
    with m1.connect() as db, db.transaction():
        goal = db.execute(
            "select g.framework_id,f.version,f.level,s.id from app_private.learner_goals g "
            "join app_private.frameworks f on f.id=g.framework_id "
            "join app_private.framework_skills fs on fs.framework_id=f.id "
            "join app_private.skills s on s.id=fs.skill_id "
            "where g.user_id=%s and g.is_current and s.code='dev_m1_sql'",
            (subject,),
        ).fetchone()
        if not goal or goal[1] != 1:
            raise ValueError("Retained M1 goal/version required")
        if db.execute("select count(*) from app_private.assessment_configs").fetchone()[0]:
            raise ValueError("Existing assessment configuration must be preserved")
        framework, _, level, skill = goal
        settings = assessment_settings(framework, skill, expert)
        db.execute(
            sql.SQL("alter role tn_assessment_api login password {} connection limit 8").format(
                sql.Literal(password)
            )
        )
        cfg = db.execute(
            "insert into app_private.assessment_configs "
            "(version,algorithm_version,scale_key,measurement_mode,settings,created_by) "
            "values(1,%s,%s,'EXPLORATORY',%s,%s) returning id",
            (ENGINE_VERSION, SCALE, Jsonb(settings), expert),
        ).fetchone()[0]
        db.execute(
            "update app_private.assessment_configs set status='PUBLISHED' where id=%s",
            (cfg,),
        )
        for index, (text, answers, difficulty) in enumerate(QUESTIONS):
            identity = f"iterprep/m2/{framework}/{index}"
            options = [{"id": chr(65 + i), "text": text} for i, text in enumerate(answers)]
            stem = (
                "[SYNTHETIC • DEV ONLY] " + text + "\nPhiên thử phần mềm, chưa hiệu chuẩn năng lực."
            )
            content_hash = hashlib.sha256(
                json.dumps(
                    {"stem": stem, "options": options, "correct_option": "A"},
                    sort_keys=True,
                    ensure_ascii=False,
                ).encode()
            ).hexdigest()
            question = db.execute(
                "insert into app_private.question_versions "
                "(version,family_key,skill_id,level,technologies,kind,origin,stem,options,"
                "correct_option,explanation,content_hash,created_by,data_scope) "
                "values(1,%s,%s,%s,array['python'],'SINGLE_CHOICE','EXPERT',%s,%s,'A',%s,%s,%s,"
                "'OPERATIONAL') returning id",
                (
                    uuid5(NAMESPACE_URL, identity),
                    skill,
                    level,
                    stem,
                    Jsonb(options),
                    "SYNTHETIC software fixture only",
                    content_hash,
                    expert,
                ),
            ).fetchone()[0]
            db.execute(
                "insert into app_private.question_sources "
                "(question_version_id,reference_url,title,license_note) "
                "values(%s,'https://example.invalid/iterprep-m2',"
                "'Synthetic software fixture','TEST ONLY')",
                (question,),
            )
            db.execute(
                "update app_private.question_versions set review_status='IN_REVIEW' where id=%s",
                (question,),
            )
            db.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(expert),))
            db.execute(
                "insert into app_private.question_reviews "
                "(question_version_id,reviewer_id,decision,reason,question_revision,rubric) "
                "select id,%s,'APPROVE',%s,revision,%s "
                "from app_private.question_versions where id=%s",
                (
                    expert,
                    LABEL,
                    Jsonb(
                        {
                            "key_confirmed": True,
                            "source_checked": True,
                            "family_checked": True,
                        }
                    ),
                    question,
                ),
            )
            db.execute(
                "insert into app_private.question_parameters "
                "(question_version_id,version,scale_key,b,kind,evidence_ref,activated_at) "
                "values(%s,1,%s,%s,'PROVISIONAL',%s,now())",
                (question, SCALE, difficulty, LABEL),
            )
    query = urlencode({"sslmode": "verify-full", "sslrootcert": str(m1.OUT / "certs/ca.pem")})
    value = {
        "assessment_database_url": (
            f"postgresql://tn_assessment_api:{quote(password, safe='')}"
            f"@127.0.0.1:{m1.PORT}/iterprep_m1?{query}"
        )
    }
    (OUT / "private").mkdir(parents=True, exist_ok=True)
    (OUT / "private/runtime.json").write_text(json.dumps(value), encoding="utf8")
    print("M2 synthetic fixture ready: 12 families, TEST/EXPLORATORY/PROVISIONAL, GACAT_V1")


def create_development_app():
    from app.assessment.service import AssessmentService
    from app.factory import create_app

    app = create_app(development_settings())
    # Existing DI test-policy admission, only after exact local target validation.
    repository = app.state.assessment_service.repo
    app.state.assessment_service = AssessmentService(repository, allow_test_configs=True)

    @app.middleware("http")
    async def evidence(request, call_next):
        response = await call_next(request)
        OUT.mkdir(parents=True, exist_ok=True)
        with (OUT / "requests.jsonl").open("a", encoding="utf8") as file:
            file.write(
                json.dumps(
                    {
                        "at": dt.datetime.now(dt.UTC).isoformat(),
                        "method": request.method,
                        "path": request.url.path,
                        "status": response.status_code,
                    }
                )
                + "\n"
            )
        return response

    return app


def serve():
    import uvicorn

    uvicorn.run(create_development_app(), host="127.0.0.1", port=8017, access_log=False)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["setup", "serve"])
    {"setup": setup, "serve": serve}[parser.parse_args().action]()

"""Synthetic-only raw exploratory flow; no calibration or production question material."""

from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.assessment.exploratory import ExploratoryService
from app.assessment.repository import AssessmentError, AssessmentRepository
from app.assessment.service import AssessmentService
from app.content.repository import CareerRepository
from app.core.database import DatabaseUnavailable
from app.core.settings import Settings
from app.identity.dependencies import get_current_user
from app.identity.principal import Principal
from app.main import create_app


@pytest.fixture
def env():
    db = Bridge()
    try:
        learner, other, expert = uuid4(), uuid4(), uuid4()
        for user in (learner, other, expert):
            db.execute("insert into auth.users(id) values(%s)", (user,))
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')", (expert,)
        )
        db.execute(
            "insert into app_private.technologies(code,name) values('python','Synthetic Python')"
        )
        frame = db.execute(
            """insert into app_private.frameworks
            (career_role_id,level,technology,version,created_by)
            select id,'FRESHER','python',1,%s from app_private.career_roles
            where code='backend_developer' returning id""",
            (expert,),
        ).fetchone()["id"]
        skills = []
        questions = []
        for i in range(6):
            skill = db.execute(
                "insert into app_private.skills(code,name) values(%s,%s) returning id",
                (f"pilot_{i}", f"Synthetic skill {i}"),
            ).fetchone()["id"]
            skills.append(skill)
            db.execute(
                "insert into app_private.framework_skills values(%s,%s,1,null,true)", (frame, skill)
            )
            for j in range(2):
                db.execute("select set_config('request.jwt.claim.sub','',false)")
                q = db.execute(
                    """insert into app_private.question_versions
                    (version,family_key,skill_id,level,technologies,kind,origin,stem,
                    options,correct_option,explanation,content_hash,created_by,data_scope)
                    values(1,%s,%s,'FRESHER',array['python'],'SINGLE_CHOICE','EXPERT',
                    %s,%s,'A','Synthetic only',%s,%s,'RESEARCH') returning id""",
                    (
                        uuid4(),
                        skill,
                        f"Synthetic {i}-{j}",
                        Jsonb([dict(id="A", text="Alpha"), dict(id="B", text="Beta")]),
                        f"{i * 2 + j:064x}",
                        expert,
                    ),
                ).fetchone()["id"]
                questions.append(q)
                db.execute(
                    """insert into app_private.question_sources
                    (question_version_id,reference_url,title,license_note)
                    values(%s,'https://example.invalid/synthetic','Synthetic','TEST ONLY')""",
                    (q,),
                )
                db.execute(
                    """update app_private.question_versions
                    set review_status='IN_REVIEW' where id=%s""",
                    (q,),
                )
                db.execute("select set_config('request.jwt.claim.sub',%s,false)", (str(expert),))
                db.execute(
                    """insert into app_private.question_reviews
                    (question_version_id,reviewer_id,decision,reason,question_revision,rubric)
                    select id,%s,'APPROVE','SYNTHETIC ONLY',revision,%s
                    from app_private.question_versions where id=%s""",
                    (
                        expert,
                        Jsonb(dict(key_confirmed=True, source_checked=True, family_checked=True)),
                        q,
                    ),
                )
        release = db.execute(
            """insert into app_private.exploratory_releases
            (framework_id,framework_revision,question_ids,status,created_by)
          select id,revision,%s,'ACTIVE',%s from app_private.frameworks where id=%s returning id""",
            (questions, expert, frame),
        ).fetchone()["id"]
        db.execute("select set_config('request.jwt.claim.sub','',false)")
        career = CareerRepository(Database(db, "tn_learning"))
        goal = career.select_goal(learner, frame, uuid4())
        runtime = Database(db, "tn_assessment")
        pilot = ExploratoryService(runtime)
        service = AssessmentService(AssessmentRepository(runtime), exploratory=pilot)
        yield SimpleNamespace(
            db=db,
            user=learner,
            other=other,
            expert=expert,
            frame=frame,
            release=release,
            skills=skills,
            questions=questions,
            career=career,
            goal=goal.id,
            service=service,
            pilot=pilot,
        )
    finally:
        db.close()


def test_goal_start_restore_replay_complete_never_creates_irt(env):
    e = env
    assert e.career.framework(e.user, e.frame).measurement_mode == "EXPLORATORY"
    assert all(s.target_theta is None for s in e.career.framework(e.user, e.frame).skills)
    assert e.service.readiness(e.user, e.goal).code == "exploratory_ready"
    key = uuid4()
    session = e.service.start(e.user, e.goal, key)
    assert e.service.start(e.user, e.goal, key) == session
    assert e.service.get(e.user).id == session.id
    for i in range(12):
        assert "correct_option" not in session.model_dump_json()
        assert not session.exploratory_summary and not session.results
        if i == 0:
            assert e.service.transition(e.user, session.id, "pause", uuid4()).status == "PAUSED"
            assert e.service.transition(e.user, session.id, "resume", uuid4()).status == "ACTIVE"
        item = session.current_item.item_id
        answer_key = uuid4()
        session = e.service.answer(e.user, session.id, item, "A" if i % 2 else "B", answer_key)
        assert (
            e.service.answer(e.user, session.id, item, "A" if i % 2 else "B", answer_key) == session
        )
    assert session.status == "COMPLETED" and not session.result_available
    assert len(session.exploratory_summary) == 6
    assert sum(s.answered for s in session.exploratory_summary) == 12
    assert sum(s.correct for s in session.exploratory_summary) == 6
    assert not session.results
    assert e.service.history(e.user, e.goal)[0]["id"] == str(session.id)
    for table in ["question_parameters", "skill_results", "assessments", "assessment_configs"]:
        assert e.db.scalar(f"select count(*) id from app_private.{table}") == 0
    assert (
        e.db.scalar(
            "select count(*) id from app_private.framework_skills where target_theta is not null"
        )
        == 0
    )


@pytest.mark.parametrize("withdraw", ["question", "release", "framework"])
def test_withdrawal_cancels_without_answer_or_result(env, withdraw):
    e = env
    session = e.service.start(e.user, e.goal, uuid4())
    if withdraw == "question":
        e.db.execute(
            "update app_private.question_versions set retired_at=now() where id=%s",
            (e.questions[0],),
        )
    elif withdraw == "release":
        e.db.execute(
            "update app_private.exploratory_releases set status='RETIRED' where id=%s", (e.release,)
        )
    else:
        e.db.execute(
            "update app_private.frameworks set revision=revision+1 where id=%s", (e.frame,)
        )
    result = e.service.answer(e.user, session.id, session.current_item.item_id, "A", uuid4())
    assert result.status == "CANCELLED" and result.answered_count == 0
    assert not result.results and not result.exploratory_summary


def test_idor_invalid_option_and_audit_failure_fail_closed(env):
    e = env
    session = e.service.start(e.user, e.goal, uuid4())
    with pytest.raises(AssessmentError, match="assessment_not_found"):
        e.service.get(e.other, session.id)
    with pytest.raises(AssessmentError, match="invalid_option"):
        e.service.answer(e.user, session.id, session.current_item.item_id, "INVALID", uuid4())
    e.db.fail_audit = True
    try:
        with pytest.raises(Exception):
            e.service.answer(e.user, session.id, session.current_item.item_id, "A", uuid4())
    finally:
        e.db.fail_audit = False
    assert e.service.get(e.user, session.id).answered_count == 0
    with pytest.raises(AssessmentError, match="exploratory_baseline_not_supported"):
        e.service.start(e.user, e.goal, uuid4(), "REASSESS", session.id)


def test_release_is_explicit_immutable_and_revocation_hides_catalog(env):
    e = env
    with pytest.raises(Exception):
        e.db.execute(
            "update app_private.exploratory_releases set per_skill=1 where id=%s", (e.release,)
        )
    e.db.execute(
        "update app_private.exploratory_releases set status='RETIRED' where id=%s", (e.release,)
    )
    assert e.career.frameworks(e.user, 100, None, None, None, None).items == []
    assert not e.service.readiness(e.user, e.goal).ready
    assert (
        e.db.scalar("select count(*) id from app_private.frameworks where status='PUBLISHED'") == 0
    )


def test_practice_reads_only_own_reserved_families_without_raw_session_access(env):
    e = env
    e.service.start(e.user, e.goal, uuid4())
    learning = Database(e.db, "tn_learning")
    with learning.transaction(e.user, read_only=True) as c:
        assert len(AssessmentRepository.exposed(c, e.user)) == 12
    with learning.transaction(e.other, read_only=True) as c:
        assert AssessmentRepository.exposed(c, e.other) == set()
    with pytest.raises(DatabaseUnavailable), learning.transaction(e.user) as c:
        c.execute("select scope,progress from app_private.exploratory_sessions")
    for role in ("anon", "authenticated", "service_role", "tn_content"):
        assert not e.db.scalar(
            "select has_function_privilege(%s,"
            "'app_private.exploratory_exposed_families()','EXECUTE') id",
            (role,),
        )
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    with learning.transaction(e.user, read_only=True) as c:
        assert AssessmentRepository.exposed(c, e.user) == set()


def test_locked_account_expires_and_no_cross_mode_results(env):
    e = env
    session = e.service.start(e.user, e.goal, uuid4())
    with pytest.raises(AssessmentError):
        e.service.comparison(e.user, session.id)
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    with pytest.raises(AssessmentError, match="forbidden"):
        e.service.get(e.user, session.id)
    e.db.execute("update public.profiles set account_status='ACTIVE' where id=%s", (e.user,))
    e.db.execute(
        """update app_private.exploratory_sessions set
        expires_at=now()-interval '1 second',created_at=now()-interval '2 hours' where id=%s""",
        (session.id,),
    )
    assert e.service.get(e.user, session.id).status == "CANCELLED"


def test_existing_mobile_http_contract_runs_parameterless_flow(env):
    e = env
    app = create_app(Settings(_env_file=None))
    app.state.assessment_service = e.service
    app.state.career_repository = e.career
    app.dependency_overrides[get_current_user] = lambda: Principal(
        e.user, uuid4(), None, None, None
    )
    with TestClient(app) as client:
        catalog = client.get("/v1/catalog/frameworks").json()["items"]
        assert catalog[0]["measurement_mode"] == "EXPLORATORY"
        assert all(s["target_theta"] is None for s in catalog[0]["skills"])
        assert client.get(f"/v1/goals/{e.goal}/assessment-readiness").json()["ready"]
        response = client.post(
            "/v1/assessments",
            json={"goal_id": str(e.goal)},
            headers={"Idempotency-Key": str(uuid4())},
        )
        assert response.status_code == 201
        session = response.json()
        for _ in range(12):
            response = client.post(
                f"/v1/assessments/{session['id']}/answers",
                json={"item_id": session["current_item"]["item_id"], "option_id": "A"},
                headers={"Idempotency-Key": str(uuid4())},
            )
            assert response.status_code == 200
            session = response.json()
        final = client.get(f"/v1/assessments/{session['id']}/result").json()
        assert final["status"] == "COMPLETED" and final["measurement_mode"] == "EXPLORATORY"
        assert not final["result_available"] and final["results"] == []
        assert len(final["exploratory_summary"]) == 6
        assert "correct_option" not in str(final)

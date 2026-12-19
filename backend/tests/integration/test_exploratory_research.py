"""Synthetic fixture checks only; no production bank, approvals or parameter values."""

from uuid import uuid4

import psycopg
import pytest
from adaptive_fixture import install_adaptive
from assessment_fixture import build_fixture
from pg_support import Bridge, Database

from app.assessment.service import AssessmentService
from app.core.database import DatabaseUnavailable


@pytest.fixture
def make_env():
    opened = []

    def create(**options):
        db = Bridge()
        opened.append(db)
        return build_fixture(db, lambda db: Database(db, "tn_assessment"), **options)

    yield create
    for db in opened:
        db.close()


@pytest.mark.parametrize("origin", ["AI", "EXPERT"])
def test_reviewed_research_gacat_restore_replay_and_no_official_results(make_env, origin):
    e = make_env(
        question_origin=origin,
        question_scope="RESEARCH",
        parameter_kind="PROVISIONAL",
        measurement_mode="EXPLORATORY",
        policy_changes={"parameter_kind": "PROVISIONAL"},
    )
    install_adaptive(e, measurement_mode="EXPLORATORY")
    assert e.service.readiness(e.user, e.goal).ready
    key = uuid4()
    s = e.service.start(e.user, e.goal, key)
    assert e.service.start(e.user, e.goal, key) == s
    assert s.measurement_mode == "EXPLORATORY"
    assert AssessmentService(e.repository, allow_test_configs=True).get(e.user, s.id) == s
    trace = e.repository.issued(e.db, s.id)["selection_trace"]
    assert trace["method"] == "GACAT_V1"
    while s.status == "ACTIVE":
        current, key = s, uuid4()
        s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", key)
        assert e.service.answer(e.user, current.id, current.current_item.item_id, "A", key) == s
    assert s.status == "COMPLETED" and not s.result_available
    assert all(x.status == "INSUFFICIENT" and x.theta_hat is None for x in s.results)
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.skill_results where theta_hat is not null"
        )
        == 0
    )
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_versions where data_scope<>'RESEARCH'"
        )
        == 0
    )


@pytest.mark.parametrize("origin", ["AI", "EXPERT"])
def test_research_remains_blocked_by_service_and_restricted_sql_for_formal_mode(make_env, origin):
    e = make_env(question_origin=origin, question_scope="RESEARCH")
    assert e.service.readiness(e.user, e.goal).code == "candidate_pool_insufficient"
    q, parameter = e.questions[0]
    with pytest.raises(DatabaseUnavailable) as error:
        with e.repository.transaction(e.user) as c:
            assessment = c.execute(
                """insert into app_private.assessments
                (goal_id,config_id,mode,scope_snapshot,expires_at)
                values(%s,%s,'INITIAL','{}',now()+interval '1 hour') returning id""",
                (e.goal, e.config),
            ).fetchone()["id"]
            c.execute(
                """insert into app_private.assessment_candidates
                select %s,id,%s,family_key from app_private.question_versions where id=%s""",
                (assessment, parameter, q),
            )
    cause = error.value.__cause__ or error.value
    assert isinstance(cause, psycopg.errors.CheckViolation)
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


def test_unreviewed_clone_cannot_enter_exploratory_through_restricted_sql(make_env):
    from pg_support import Database

    from app.questions.repository import QuestionRepository

    e = make_env(
        question_origin="AI",
        question_scope="RESEARCH",
        parameter_kind="PROVISIONAL",
        measurement_mode="EXPLORATORY",
        policy_changes={"parameter_kind": "PROVISIONAL"},
    )
    repo = QuestionRepository(Database(e.db, "tn_content"))
    source = repo.get(e.expert, e.questions[0][0])
    draft = repo.clone(e.expert, source.id, source.revision, uuid4())
    parameter = e.db.execute(
        """insert into app_private.question_parameters
        (question_version_id,version,scale_key,b,kind,evidence_ref,activated_at)
        values(%s,1,'synthetic-test-scale',0,'PROVISIONAL','SYNTHETIC ONLY',now()) returning id""",
        (draft.id,),
    ).fetchone()["id"]
    with pytest.raises(DatabaseUnavailable) as error:
        with e.repository.transaction(e.user) as c:
            assessment = c.execute(
                """insert into app_private.assessments
                (goal_id,config_id,mode,scope_snapshot,expires_at)
                values(%s,%s,'INITIAL','{}',now()+interval '1 hour') returning id""",
                (e.goal, e.config),
            ).fetchone()["id"]
            c.execute(
                "insert into app_private.assessment_candidates values(%s,%s,%s,%s)",
                (assessment, draft.id, parameter, draft.family_key),
            )
    assert isinstance(error.value.__cause__ or error.value, psycopg.errors.CheckViolation)
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0

from datetime import timedelta
from uuid import uuid4

import pytest
from assessment_fixture import build_fixture
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.assessment.repository import AssessmentError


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


@pytest.mark.parametrize(
    "options",
    [
        {"parameter_kind": "PROVISIONAL"},
        {"parameter_scale": "wrong-scale"},
        {"question_scope": "RESEARCH"},
    ],
)
def test_wrong_kind_scale_or_research_cannot_open_pool(make_env, options):
    e = make_env(**options)
    assert e.service.readiness(e.user, e.goal).code == "candidate_pool_insufficient"
    with pytest.raises(AssessmentError, match="candidate_pool_insufficient"):
        e.service.start(e.user, e.goal, uuid4())
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


def test_framework_not_published_and_no_config(make_env):
    e = make_env()
    e.db.execute("update app_private.frameworks set status='RETIRED' where id=%s", (e.framework,))
    assert e.service.readiness(e.user, e.goal).code == "framework_not_published"
    other = make_env()
    other.db.execute(
        "update app_private.assessment_configs set status='RETIRED' where id=%s", (other.config,)
    )
    assert (
        other.service.readiness(other.user, other.goal).code == "measurement_configuration_missing"
    )


def test_retired_or_exposed_bank_is_insufficient(make_env):
    e = make_env()
    e.db.execute("update app_private.question_versions set retired_at=now()")
    assert e.service.readiness(e.user, e.goal).code == "candidate_pool_insufficient"


def test_missing_boundary_policy_rejected_before_creating_session(make_env):
    e = make_env(policy_changes={"boundary": {}})
    assert e.service.readiness(e.user, e.goal).code == "measurement_configuration_invalid"
    assert e.db.scalar("select count(*) as id from app_private.assessments") == 0


def test_issued_item_expiry_cancels_without_posterior_update(make_env, monkeypatch):
    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    key = uuid4()
    deadline = s.current_item.expires_at + timedelta(seconds=1)
    monkeypatch.setattr(e.repository, "now", lambda c: deadline)
    with pytest.raises(AssessmentError, match="item_expired"):
        e.service.answer(e.user, s.id, s.current_item.item_id, "A", key)
    with pytest.raises(AssessmentError, match="item_expired"):
        e.service.answer(e.user, s.id, s.current_item.item_id, "A", key)
    current = e.service.get(e.user, s.id)
    assert current.status == "CANCELLED" and current.answered_count == 0
    assert e.db.scalar("select count(*) as id from app_private.skill_results") == 0


def test_session_expiry_and_wrong_session_item(make_env, monkeypatch):
    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    with pytest.raises(AssessmentError, match="item_not_current"):
        e.service.answer(e.user, s.id, uuid4(), "A", uuid4())
    monkeypatch.setattr(e.repository, "now", lambda c: s.expires_at + timedelta(seconds=1))
    with pytest.raises(AssessmentError, match="assessment_expired"):
        e.service.transition(e.user, s.id, "pause", uuid4())
    assert e.service.get(e.user, s.id).status == "CANCELLED"


def test_corrupt_posterior_config_blocks_restore(make_env):
    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    saved = e.repository.states(e.db, s.id)[0]
    info = saved["diagnosis_state"]
    info["posterior"]["config_fingerprint"] = "tampered"
    e.db.execute(
        "update app_private.assessment_skill_states set diagnosis_state=%s "
        "where assessment_id=%s and skill_id=%s",
        (Jsonb(info), s.id, saved["skill_id"]),
    )
    with pytest.raises(AssessmentError, match="measurement_state_invalid"):
        e.service.get(e.user, s.id)


def test_boundary_error_rolls_back_answer_and_sticky_boundary_blocks_results(make_env, monkeypatch):
    import app.assessment.service as module

    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    before = e.service.get(e.user, s.id)

    def failed(*args, **kwargs):
        raise ValueError("SYNTHETIC diagnostic error")

    with monkeypatch.context() as patch:
        patch.setattr(module, "diagnostics", failed)
        with pytest.raises(AssessmentError, match="measurement_update_failed"):
            e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    assert e.service.get(e.user, s.id) == before
    # Trigger boundary warnings via TEST policy only; official runtime rejects this config.
    settings = e.settings["assessment_service"]["boundary"].copy()
    settings["distance_threshold"] = 5.0
    stressed = make_env(policy_changes={"boundary": settings})
    session = stressed.service.start(stressed.user, stressed.goal, uuid4())
    while session.status == "ACTIVE":
        session = stressed.service.answer(
            stressed.user, session.id, session.current_item.item_id, "A", uuid4()
        )
    assert session.status == "COMPLETED" and not session.result_available
    assert all(r.status == "INSUFFICIENT" and r.theta_hat is None for r in session.results)
    assert all(
        x["diagnosis_state"]["boundary"]["warning"]
        for x in stressed.repository.states(stressed.db, session.id)
    )


def test_repeated_next_returns_same_issue_and_family_exposure_is_immediate(make_env):
    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    for _ in range(3):
        assert e.service.next_item(e.user, s.id, uuid4()).current_item == s.current_item
    assert e.db.scalar("select count(*) as id from app_private.question_exposures") == 1
    assert e.db.scalar("select count(*) as id from app_private.assessment_items") == 1


def test_resume_or_next_cannot_reissue_an_expired_item(make_env, monkeypatch):
    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    e.service.transition(e.user, s.id, "pause", uuid4())
    monkeypatch.setattr(
        e.repository, "now", lambda c: s.current_item.expires_at + timedelta(seconds=1)
    )
    with pytest.raises(AssessmentError, match="item_expired"):
        e.service.transition(e.user, s.id, "resume", uuid4())
    assert e.service.get(e.user, s.id).status == "CANCELLED"


def test_withdrawn_current_item_is_void_before_next_issue(make_env):
    e = make_env()
    s = e.service.start(e.user, e.goal, uuid4())
    q = e.db.execute(
        "select question_version_id from app_private.assessment_items where id=%s",
        (s.current_item.item_id,),
    ).fetchone()["question_version_id"]
    e.db.execute("update app_private.question_versions set retired_at=now() where id=%s", (q,))
    next_session = e.service.next_item(e.user, s.id, uuid4())
    assert next_session.current_item.item_id != s.current_item.item_id
    assert next_session.answered_count == 0
    assert (
        e.db.scalar("select count(*) as id from app_private.assessment_items where state='VOID'")
        == 1
    )
    assert e.db.scalar("select count(*) as id from app_private.question_exposures") == 2


def test_exploratory_parameters_never_become_official_result(make_env):
    e = make_env(
        parameter_kind="PROVISIONAL",
        measurement_mode="EXPLORATORY",
        policy_changes={"parameter_kind": "PROVISIONAL"},
    )
    session = e.service.start(e.user, e.goal, uuid4())
    assert session.measurement_mode == "EXPLORATORY"
    while session.status == "ACTIVE":
        session = e.service.answer(e.user, session.id, session.current_item.item_id, "A", uuid4())
    assert session.status == "COMPLETED" and not session.result_available
    assert all(
        result.status == "INSUFFICIENT" and result.theta_hat is None for result in session.results
    )

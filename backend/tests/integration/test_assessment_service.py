from uuid import uuid4

import pytest
from assessment_fixture import build_fixture
from pg_support import Bridge, Database

from app.assessment.repository import AssessmentError
from app.assessment.service import AssessmentService


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield build_fixture(db, lambda db: Database(db, "tn_assessment"))
    finally:
        db.close()


def test_initial_restore_answer_replay_and_primary_skill_only(env):
    service = env.service
    assert service.readiness(env.user, env.goal).ready
    key = uuid4()
    start = service.start(env.user, env.goal, key)
    assert start.current_item and start.answered_count == 0
    assert service.start(env.user, env.goal, key) == start
    assert service.get(env.user, start.id).current_item == start.current_item
    assert service.get(env.user).id == start.id
    fresh = AssessmentService(env.repository, allow_test_configs=True)
    assert fresh.get(env.user, start.id) == service.get(env.user, start.id)
    before = {str(x["skill_id"]): x for x in env.repository.states(env.db, start.id)}
    answer_key = uuid4()
    after = service.answer(env.user, start.id, start.current_item.item_id, "A", answer_key)
    assert after.answered_count == 1
    assert service.answer(env.user, start.id, start.current_item.item_id, "A", answer_key) == after
    states = env.repository.states(env.db, start.id)
    for state in states:
        if str(state["skill_id"]) == str(start.current_item.skill_id):
            assert state["answered_count"] == 1
        else:
            assert state == before[str(state["skill_id"])]
    with pytest.raises(AssessmentError, match="idempotency_conflict"):
        service.answer(env.user, start.id, start.current_item.item_id, "B", answer_key)
    with pytest.raises(AssessmentError, match="item_not_current"):
        service.answer(env.user, start.id, start.current_item.item_id, "A", uuid4())
    # Answer the other primary skill: TEST completion is never an official conclusion.
    final = service.answer(env.user, start.id, after.current_item.item_id, "B", uuid4())
    assert final.status == "COMPLETED" and not final.result_available
    assert all(r.status == "INSUFFICIENT" and r.theta_hat is None for r in final.results)
    assert service.get(env.user, start.id).status == "COMPLETED"
    assert env.db.scalar("select count(*) as id from app_private.question_exposures") == 2


def test_pause_resume_cancel_and_no_result(env):
    session = env.service.start(env.user, env.goal, uuid4())
    assert env.service.transition(env.user, session.id, "pause", uuid4()).status == "PAUSED"
    with pytest.raises(AssessmentError, match="assessment_not_active"):
        env.service.answer(env.user, session.id, session.current_item.item_id, "A", uuid4())
    restored = env.service.transition(env.user, session.id, "resume", uuid4())
    assert restored.current_item == session.current_item
    env.service.transition(env.user, session.id, "pause", uuid4())
    cancelled = env.service.transition(env.user, session.id, "cancel", uuid4())
    assert cancelled.status == "CANCELLED" and not cancelled.result_available
    assert env.db.scalar("select count(*) as id from app_private.skill_results") == 0


def test_idor_and_locked_account(env):
    session = env.service.start(env.user, env.goal, uuid4())
    with pytest.raises(AssessmentError, match="assessment_not_found"):
        env.service.get(env.other, session.id)
    with pytest.raises(AssessmentError, match="assessment_not_found"):
        env.service.answer(env.other, session.id, session.current_item.item_id, "A", uuid4())
    env.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (env.user,))
    with pytest.raises(AssessmentError, match="forbidden"):
        env.service.get(env.user, session.id)


def test_test_config_not_available_in_runtime(env):
    runtime = AssessmentService(env.repository)
    assert runtime.readiness(env.user, env.goal).code == "measurement_configuration_invalid"
    with pytest.raises(AssessmentError, match="measurement_configuration_invalid"):
        runtime.start(env.user, env.goal, uuid4())


def test_invalid_answer_or_audit_failure_rolls_back_everything(env):
    session = env.service.start(env.user, env.goal, uuid4())
    before = env.service.get(env.user, session.id)
    with pytest.raises(AssessmentError, match="invalid_option"):
        env.service.answer(
            env.user, session.id, session.current_item.item_id, "not-an-option", uuid4()
        )
    assert env.service.get(env.user, session.id) == before
    env.db.fail_audit = True
    try:
        with pytest.raises(Exception):
            env.service.answer(env.user, session.id, session.current_item.item_id, "A", uuid4())
    finally:
        env.db.fail_audit = False
    assert env.service.get(env.user, session.id) == before


def test_no_answer_key_or_internal_trace_in_learner_response(env):
    session = env.service.start(env.user, env.goal, uuid4())
    text = session.model_dump_json()
    for forbidden in [
        "correct_option",
        "explanation",
        "distractor_tags",
        "selection_trace",
        "candidate_pool",
        "log_weights",
        "parameter_id",
        '"b"',
    ]:
        assert forbidden not in text
    with pytest.raises(AssessmentError, match="stop_condition_not_met"):
        env.service.finish(env.user, session.id, uuid4())


def test_http_answer_contract_idor_and_replay_with_database_service(env):
    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.dependencies import get_current_user
    from app.identity.principal import Principal
    from app.main import create_app

    application = create_app(
        Settings(
            _env_file=None,
            database_url="",
            learning_database_url="",
            content_database_url="",
            assessment_database_url="",
        )
    )
    application.state.assessment_service = env.service
    application.dependency_overrides[get_current_user] = lambda: Principal(
        env.user, uuid4(), None, None, None
    )
    with TestClient(application) as client:
        key = str(uuid4())
        started = client.post(
            "/v1/assessments",
            json={"goal_id": str(env.goal), "mode": "INITIAL"},
            headers={"Idempotency-Key": key},
        )
        assert started.status_code == 201
        body = started.json()
        identifier = body["id"]
        item = body["current_item"]["item_id"]
        bad = client.post(
            f"/v1/assessments/{identifier}/answers",
            json={"item_id": item, "option_id": "A", "is_correct": True},
            headers={"Idempotency-Key": str(uuid4())},
        )
        assert bad.status_code == 422
        headers = {"Idempotency-Key": str(uuid4())}
        payload = {"item_id": item, "option_id": "A"}
        response = client.post(
            f"/v1/assessments/{identifier}/answers", json=payload, headers=headers
        )
        replay = client.post(f"/v1/assessments/{identifier}/answers", json=payload, headers=headers)
        assert (
            response.status_code == replay.status_code == 200 and response.json() == replay.json()
        )
        assert response.json()["answered_count"] == 1
        conflict = client.post(
            f"/v1/assessments/{identifier}/answers",
            json={**payload, "option_id": "B"},
            headers=headers,
        )
        assert (
            conflict.status_code == 409
            and conflict.json()["detail"]["code"] == "idempotency_conflict"
        )
        for forbidden in ["correct_option", "explanation", "selection_trace", "distractor_tags"]:
            assert forbidden not in response.text
        application.dependency_overrides[get_current_user] = lambda: Principal(
            env.other, uuid4(), None, None, None
        )
        assert client.get(f"/v1/assessments/{identifier}").status_code == 404

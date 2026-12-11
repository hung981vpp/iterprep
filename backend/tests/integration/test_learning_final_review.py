"""SYNTHETIC final-review regressions; no real learner/expert/provider data."""

from uuid import uuid4

import pytest
from ai_fixture import source
from learning_fixture import confirmed_plan, generated_practice, plan_output, setup_learning
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb
from test_worker_ingestion import replace_ingestion_policy

from app.core.database import DatabaseUnavailable
from app.learning.context import ContextError
from app.learning.service import LearningError


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield setup_learning(db, lambda d, role="tn_assessment": Database(d, role))
    finally:
        db.close()


def finish_assessment(e, mode="REASSESS"):
    session = e.service.start(
        e.user, e.goal, uuid4(), mode, e.assessment if mode == "REASSESS" else None
    )
    while session.status == "ACTIVE":
        session = e.service.answer(e.user, session.id, session.current_item.item_id, "A", uuid4())
    assert session.result_available
    return session


def finish_learning(e, plan):
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    e.learning.practice.answer(e.user, item["id"], "A", uuid4())


def retire_evidence(e):
    e.db.execute(
        "update app_private.question_parameters set "
        "retired_at=clock_timestamp() where id=(select ac.parameter_id from "
        "app_private.assessment_candidates ac join "
        "app_private.assessment_items i on i.assessment_id=ac.assessment_id "
        "and i.question_version_id=ac.question_version_id where "
        "i.assessment_id=%s and i.state='ANSWERED' limit 1)",
        (e.assessment,),
    )


def test_early_reassessment_never_completes_learning_milestone_or_adjusts(env):
    e = env
    plan = confirmed_plan(e)
    early = finish_assessment(e)
    historical = e.service.get(e.user, early.id)
    finish_learning(e, plan)
    milestone = plan["tasks"][-1]["id"]
    with pytest.raises(LearningError, match="learning_reassessment_temporal_ineligible"):
        e.learning.complete_task(e.user, milestone, uuid4(), early.id)
    with pytest.raises(ContextError, match="learning_reassessment_temporal_ineligible"):
        e.learning.request_adjustment(e.user, plan["id"], early.id, uuid4())
    assert e.service.get(e.user, early.id) == historical
    assert e.service.comparison(e.user, early.id)["comparable"] is True
    assert e.learning.get(e.user, plan["id"])["tasks"][-1]["status"] == "PENDING"
    with pytest.raises(DatabaseUnavailable):
        with e.learning_db.transaction(e.user) as c:
            c.execute(
                "update app_private.learning_tasks set "
                "status='COMPLETED',completed_at=clock_timestamp(),"
                "reassessment_evidence=%s where id=%s",
                (Jsonb({"assessment_id": str(early.id)}), milestone),
            )
    assert (
        e.db.execute(
            "select reassessment_evidence from app_private.learning_tasks where id=%s", (milestone,)
        ).fetchone()["reassessment_evidence"]
        == {}
    )
    # A later independent assessment is eligible. Nothing changes the early measurement.
    later = finish_assessment(e)
    done = e.learning.complete_task(e.user, milestone, uuid4(), later.id)
    assert done["tasks"][-1]["reassessment_id"] == str(later.id)
    pin = e.db.execute(
        "select reassessment_evidence from app_private.learning_tasks where id=%s", (milestone,)
    ).fetchone()["reassessment_evidence"]
    assert pin["plan_id"] == plan["id"] and pin["baseline_id"] == str(e.assessment)
    assert pin["assessment_id"] == str(later.id) and len(pin["required_tasks"]) == 2
    assert pin["assessment_started_at"] > pin["ready_after"]
    with pytest.raises(DatabaseUnavailable):
        with e.learning_db.transaction(e.user) as c:
            c.execute(
                "update app_private.learning_tasks set reassessment_evidence=%s where id=%s",
                (Jsonb(pin | {"assessment_id": str(early.id)}), milestone),
            )
    with pytest.raises(DatabaseUnavailable):
        with e.learning_db.transaction(e.user) as c:
            c.execute(
                "update app_private.learning_tasks set "
                "completed_at=completed_at-interval '1 day' where id=%s",
                (plan["tasks"][0]["id"],),
            )
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_adjustment(e.user, plan["id"], later.id, uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    assert e.learning.materialize(e.user, job.id, uuid4())["status"] == "DRAFT"


def test_reassessment_started_during_learning_is_ineligible_even_if_answered_later(env):
    e = env
    plan = confirmed_plan(e)
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    # Generate and release first; an open assessment must not feed practice content.
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    session = e.service.start(e.user, e.goal, uuid4(), "REASSESS", e.assessment)
    e.learning.practice.answer(e.user, item["id"], "A", uuid4())
    while session.status == "ACTIVE":
        session = e.service.answer(e.user, session.id, session.current_item.item_id, "A", uuid4())
    assert session.result_available
    with pytest.raises(LearningError, match="learning_reassessment_temporal_ineligible"):
        e.learning.complete_task(e.user, plan["tasks"][-1]["id"], uuid4(), session.id)


@pytest.mark.parametrize("withdrawal", ["source", "config", "evidence"])
def test_stale_active_plan_recovery_is_explicit_and_never_carries_progress(env, withdrawal):
    e = env
    plan = confirmed_plan(e)
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    old = e.db.execute(
        "select * from app_private.learning_plans where id=%s", (plan["id"],)
    ).fetchone()
    if withdrawal == "source":
        e.db.execute(
            "update app_private.source_versions set status='RETIRED' where id=%s",
            (e.ai_source_ids[0],),
        )
        assert (
            e.learning.recovery_readiness(e.user, plan["id"])["code"]
            == "current_knowledge_sources_required"
        )
        current_source, _, _ = source(e)
        e.ai_source_ids = [current_source["id"]]
    elif withdrawal == "config":
        replace_ingestion_policy(e)
    else:
        retire_evidence(e)
        assert (
            e.learning.recovery_readiness(e.user, plan["id"])["code"] == "new_assessment_required"
        )
        assessment = finish_assessment(e, "INITIAL")
        e.assessment = assessment.id
    assert not e.learning.active(e.user, e.goal)["usable"]
    readiness = e.learning.recovery_readiness(e.user, plan["id"])
    assert readiness["ready"] and readiness["carry_progress"] is False
    e.provider.outputs = [plan_output(e)]
    key = uuid4()
    job = e.learning.request_replacement(e.user, plan["id"], readiness["assessment_id"], key)
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    draft = e.learning.materialize(e.user, job.id, uuid4())
    assert draft["status"] == "DRAFT" and draft["parent_plan_id"] == plan["id"]
    assert all(t["status"] == "PENDING" and t["carried_from_id"] is None for t in draft["tasks"])
    assert (
        e.db.execute(
            "select * from app_private.learning_plans where id=%s", (plan["id"],)
        ).fetchone()
        == old
    )
    result = e.learning.transition(e.user, draft["id"], "confirm", uuid4())
    assert result["status"] == "ACTIVE" and result["usable"]
    assert e.learning.get(e.user, plan["id"])["status"] == "SUPERSEDED"
    assert (
        e.learning.request_replacement(e.user, plan["id"], readiness["assessment_id"], key) == job
    )
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.learning_plans where "
            "goal_id=%s and status='ACTIVE'",
            (e.goal,),
        )
        == 1
    )
    with pytest.raises(DatabaseUnavailable):
        with e.learning_db.transaction(e.user) as c:
            c.execute(
                "update app_private.learning_tasks set carried_from_id=%s where id=%s",
                (plan["tasks"][0]["id"], draft["tasks"][0]["id"]),
            )


def test_job_replay_precedes_mutable_plan_task_validation(env):
    e = env
    e.provider.outputs = [plan_output(e)]
    plan_key = uuid4()
    plan_job = e.learning.request_plan(e.user, e.goal, e.assessment, plan_key)
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    plan = e.learning.materialize(e.user, plan_job.id, uuid4())
    e.learning.transition(e.user, plan["id"], "confirm", uuid4())
    assert e.learning.request_plan(e.user, e.goal, e.assessment, plan_key) == plan_job
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    from ai_fixture import chunks, question

    e.provider.outputs = [question(e, chunks(e), stem=f"SYNTHETIC replay {uuid4()}")]
    key = uuid4()
    task = plan["tasks"][1]["id"]
    job = e.learning.request_generation(e.user, task, "STANDARD", key)
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    from learning_fixture import release

    release(e, job.id)
    item = e.learning.practice.issue(e.user, task, uuid4())
    e.learning.practice.answer(e.user, item["id"], "A", uuid4())
    assert e.learning.request_generation(e.user, task, "STANDARD", key) == job
    with pytest.raises(LearningError, match="idempotency_conflict"):
        e.learning.request_generation(e.user, task, "CHALLENGING", key)
    with pytest.raises(LearningError, match="idempotency_conflict"):
        e.learning.request_plan(e.user, e.goal, uuid4(), plan_key)
    assessment = finish_assessment(e)
    e.learning.complete_task(e.user, plan["tasks"][-1]["id"], uuid4(), assessment.id)
    e.provider.outputs = [plan_output(e)]
    adjust_key = uuid4()
    adjust = e.learning.request_adjustment(e.user, plan["id"], assessment.id, adjust_key)
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    draft = e.learning.materialize(e.user, adjust.id, uuid4())
    e.learning.transition(e.user, draft["id"], "confirm", uuid4())
    assert e.learning.request_adjustment(e.user, plan["id"], assessment.id, adjust_key) == adjust
    assert e.learning.request_generation(e.user, task, "STANDARD", key) == job
    with pytest.raises(LearningError, match="idempotency_conflict"):
        e.learning.request_adjustment(e.user, plan["id"], uuid4(), adjust_key)
    before = len(e.provider.calls)
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    for action in [
        lambda: e.learning.request_plan(e.user, e.goal, e.assessment, plan_key),
        lambda: e.learning.request_generation(e.user, task, "STANDARD", key),
        lambda: e.learning.request_adjustment(e.user, plan["id"], assessment.id, adjust_key),
    ]:
        with pytest.raises(LearningError, match="forbidden"):
            action()
    assert len(e.provider.calls) == before


def test_recovery_requires_stale_owned_plan_and_preserves_audit_rollback(env):
    e = env
    plan = confirmed_plan(e)
    assert e.learning.recovery_readiness(e.user, plan["id"])["code"] == "plan_recovery_not_required"
    with pytest.raises(LearningError, match="plan_recovery_not_required"):
        e.learning.request_replacement(e.user, plan["id"], e.assessment, uuid4())
    with pytest.raises(LearningError, match="plan_not_found"):
        e.learning.recovery_readiness(e.other, plan["id"])
    replace_ingestion_policy(e)
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_replacement(e.user, plan["id"], e.assessment, uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    draft = e.learning.materialize(e.user, job.id, uuid4())
    e.db.fail_audit = True
    try:
        with pytest.raises(DatabaseUnavailable):
            e.learning.transition(e.user, draft["id"], "confirm", uuid4())
    finally:
        e.db.fail_audit = False
    assert e.learning.get(e.user, plan["id"])["status"] == "ACTIVE"
    assert e.learning.get(e.user, draft["id"])["status"] == "DRAFT"


def test_http_learning_jobs_replay_creation_receipts_after_state_changes(env):
    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.dependencies import get_current_user
    from app.identity.principal import Principal
    from app.main import create_app

    e = env
    application = create_app(
        Settings(
            _env_file=None,
            database_url="",
            learning_database_url="",
            agents_database_url="",
            assessment_database_url="",
            content_database_url="",
            rag_database_url="",
            openai_api_key="",
        )
    )
    application.state.learning_service = e.learning
    application.dependency_overrides[get_current_user] = lambda: Principal(
        e.user, uuid4(), None, None, None
    )
    with TestClient(application) as client:

        def post(path, body, key, status=202):
            response = client.post("/v1" + path, json=body, headers={"Idempotency-Key": str(key)})
            assert response.status_code == status, response.text
            return response.json()

        e.provider.outputs = [plan_output(e)]
        key = uuid4()
        path = f"/goals/{e.goal}/learning-plan-jobs"
        body = {"assessment_id": str(e.assessment)}
        receipt = post(path, body, key)
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        plan = e.learning.materialize(e.user, receipt["id"], uuid4())
        e.learning.transition(e.user, plan["id"], "confirm", uuid4())
        assert post(path, body, key) == receipt
        assert (
            post(path, {"assessment_id": str(uuid4())}, key, 409)["detail"]["code"]
            == "idempotency_conflict"
        )
        finish_learning(e, plan)
        # Existing generation receipt is immutable even after its task completed.
        row = e.db.execute(
            "select idempotency_key,response_meta from "
            "app_private.request_receipts where operation='ai.create' and "
            "resource_id in (select id from app_private.ai_runs where "
            "request_data->'request'->>'task_id'=%s)",
            (plan["tasks"][1]["id"],),
        ).fetchone()
        path = f"/tasks/{plan['tasks'][1]['id']}/practice-generations"
        assert (
            post(path, {"difficulty": "STANDARD"}, row["idempotency_key"]) == row["response_meta"]
        )
        assert (
            post(path, {"difficulty": "INTRODUCTORY"}, row["idempotency_key"], 409)["detail"][
                "code"
            ]
            == "idempotency_conflict"
        )
        reassess = finish_assessment(e)
        post(
            f"/tasks/{plan['tasks'][-1]['id']}/complete",
            {"assessment_id": str(reassess.id)},
            uuid4(),
            200,
        )
        e.provider.outputs = [plan_output(e)]
        path = f"/plans/{plan['id']}/adjustments"
        key = uuid4()
        body = {"assessment_id": str(reassess.id)}
        receipt = post(path, body, key)
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        draft = e.learning.materialize(e.user, receipt["id"], uuid4())
        e.learning.transition(e.user, draft["id"], "confirm", uuid4())
        assert post(path, body, key) == receipt
        assert (
            post(path, {"assessment_id": str(uuid4())}, key, 409)["detail"]["code"]
            == "idempotency_conflict"
        )


def test_replacement_does_not_queue_without_current_accepted_learning_policy(env):
    e = env
    plan = confirmed_plan(e)
    cfg = e.db.execute(
        "select * from app_private.operation_configs where id=%s", (e.operation_config,)
    ).fetchone()
    settings = cfg["settings"]
    settings.pop("learning_service")
    e.db.execute(
        "update app_private.operation_configs set status='RETIRED' where id=%s", (cfg["id"],)
    )
    new = e.db.execute(
        "insert into app_private.operation_configs(version,settings,created_by) "
        "values(%s,%s,%s) returning id",
        (cfg["version"] + 1, Jsonb(settings), e.expert),
    ).fetchone()["id"]
    e.db.execute("update app_private.operation_configs set status='ACTIVE' where id=%s", (new,))
    before = e.db.scalar("select count(*) as id from app_private.ai_runs")
    calls = len(e.provider.calls)
    assert (
        e.learning.recovery_readiness(e.user, plan["id"])["code"]
        == "learning_policy_missing_or_invalid"
    )
    with pytest.raises(LearningError, match="learning_policy_missing_or_invalid"):
        e.learning.request_replacement(e.user, plan["id"], e.assessment, uuid4())
    assert e.db.scalar("select count(*) as id from app_private.ai_runs") == before
    assert len(e.provider.calls) == calls

import json
from uuid import uuid4

import pytest
from learning_fixture import (
    confirmed_plan,
    generated_practice,
    make_plan,
    plan_output,
    setup_learning,
)
from pg_support import Bridge, Database

from app.core.database import DatabaseUnavailable
from app.learning.service import LearningError


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield setup_learning(db, lambda d, role="tn_assessment": Database(d, role))
    finally:
        db.close()


def study(e, plan):
    task = next(t for t in plan["tasks"] if t["task_type"] == "STUDY")
    return e.learning.complete_task(e.user, task["id"], uuid4())


def test_draft_consumption_confirm_prerequisites_and_replay(env):
    e = env
    plan = make_plan(e)
    assert plan["status"] == "DRAFT" and plan["usable"] is True
    assert e.learning.active(e.user, e.goal) is None
    assert e.learning.materialize(e.user, plan["ai_run_id"], uuid4())["id"] == plan["id"]
    key = uuid4()
    active = e.learning.transition(e.user, plan["id"], "confirm", key)
    assert e.learning.transition(e.user, plan["id"], "confirm", key) == active
    assert active["status"] == "ACTIVE"
    with pytest.raises(LearningError, match="task_prerequisite_incomplete"):
        e.learning.complete_task(e.user, active["tasks"][1]["id"], uuid4())
    updated = study(e, active)
    assert updated["tasks"][0]["status"] == "COMPLETED"
    with pytest.raises(LearningError, match="practice_criteria_not_met"):
        e.learning.complete_task(e.user, active["tasks"][1]["id"], uuid4())
    with pytest.raises(LearningError, match="plan_not_found"):
        e.learning.get(e.other, plan["id"])
    assert e.db.scalar("select count(*) as id from app_private.learning_plans") == 1


def test_practice_release_feedback_replay_progress_and_no_ability_mutation(env):
    e = env
    plan = confirmed_plan(e)
    before = e.db.execute(
        "select * from app_private.assessment_skill_states order by assessment_id,skill_id"
    ).fetchall()
    results = e.db.execute(
        "select * from app_private.skill_results order by assessment_id,skill_id"
    ).fetchall()
    study(e, plan)
    job, task = generated_practice(e, plan)
    with e.learning_db.transaction(e.user, read_only=True) as c:
        status = c.execute(
            "select app_private.practice_generation_status(%s) as value", (job.id,)
        ).fetchone()["value"]
    assert status["practice_ready"] is True
    key = uuid4()
    issued = e.learning.practice.issue(e.user, task["id"], key)
    assert e.learning.practice.issue(e.user, task["id"], key) == issued
    assert issued["feedback"] is None and "correct_option" not in json.dumps(issued)
    item = e.db.execute(
        "select * from app_private.practice_items where id=%s", (issued["id"],)
    ).fetchone()
    assert str(item["question_version_id"]) == job.id
    hint_key = uuid4()
    hint = e.learning.practice.hint(e.user, issued["id"], hint_key)
    assert (
        e.learning.practice.hint(e.user, issued["id"], hint_key) == hint and hint["hint_count"] == 1
    )
    key = uuid4()
    answered = e.learning.practice.answer(e.user, issued["id"], "A", key)
    assert e.learning.practice.answer(e.user, issued["id"], "A", key) == answered
    assert (
        answered["feedback"]["is_correct"] is True
        and answered["feedback"]["ability_updated"] is False
    )
    assert e.learning.practice.get(e.user, issued["id"])["feedback"] == answered["feedback"]
    assert e.learning.get(e.user, plan["id"])["tasks"][1]["status"] == "COMPLETED"
    with pytest.raises(LearningError, match="idempotency_conflict"):
        e.learning.practice.answer(e.user, issued["id"], "B", key)
    assert (
        e.db.execute(
            "select * from app_private.assessment_skill_states order by assessment_id,skill_id"
        ).fetchall()
        == before
    )
    assert (
        e.db.execute(
            "select * from app_private.skill_results order by assessment_id,skill_id"
        ).fetchall()
        == results
    )
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_exposures where context_id=%s",
            (issued["id"],),
        )
        == 2
    )
    report = e.learning.practice.report(e.user, issued["id"], "SYNTHETIC report", uuid4())
    assert report["status"] == "OPEN"


def test_draft_candidate_never_issued_without_release(env):
    e = env
    plan = confirmed_plan(e)
    study(e, plan)
    job, task = generated_practice(e, plan, release_candidate=False)
    with e.learning_db.transaction(e.user, read_only=True) as c:
        state = c.execute(
            "select app_private.practice_generation_status(%s) as value", (job.id,)
        ).fetchone()["value"]
    assert state["practice_ready"] is False and state["review_status"] == "DRAFT"
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    row = e.db.execute(
        "select question_version_id from app_private.practice_items where id=%s", (item["id"],)
    ).fetchone()
    assert (
        str(row["question_version_id"]) != job.id
    )  # Valid pre-existing expert fallback is allowed.


@pytest.mark.parametrize("change", ["policy", "goal", "source"])
def test_stale_run_cannot_materialize_and_no_partial_plan(env, change):
    e = env
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_plan(e.user, e.goal, e.assessment, uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    if change == "policy":
        e.db.execute(
            "update app_private.operation_configs set status='RETIRED' where id=%s",
            (e.operation_config,),
        )
    elif change == "goal":
        e.db.execute("update app_private.learner_goals set is_current=false where id=%s", (e.goal,))
    else:
        e.db.execute(
            "update app_private.source_versions set status='RETIRED' where id=%s",
            (e.ai_source_ids[0],),
        )
    with pytest.raises(LearningError):
        e.learning.materialize(e.user, job.id, uuid4())
    assert e.db.scalar("select count(*) as id from app_private.learning_plans") == 0


def test_practice_audit_failure_rolls_back_answer_exposure_and_progress(env):
    e = env
    plan = confirmed_plan(e)
    study(e, plan)
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    e.db.fail_audit = True
    try:
        with pytest.raises(DatabaseUnavailable):
            e.learning.practice.answer(e.user, item["id"], "A", uuid4())
    finally:
        e.db.fail_audit = False
    row = e.db.execute(
        "select state,selected_option from app_private.practice_items where id=%s", (item["id"],)
    ).fetchone()
    assert row == {"state": "ISSUED", "selected_option": None}
    assert e.learning.get(e.user, plan["id"])["tasks"][1]["status"] == "PENDING"
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_exposures where context_id=%s",
            (item["id"],),
        )
        == 1
    )


def test_reassessment_independent_pool_and_same_scale_comparison(env):
    e = env
    initial = e.db.execute(
        "select * from app_private.assessments where id=%s", (e.assessment,)
    ).fetchone()
    current = e.service.start(e.user, e.goal, uuid4(), "REASSESS", e.assessment)
    assert current.answered_count == 0
    for _ in range(2):
        current = e.service.answer(e.user, current.id, current.current_item.item_id, "A", uuid4())
    assert current.status == "COMPLETED"
    comparison = e.service.comparison(e.user, current.id)
    assert (
        comparison["comparable"] is True and comparison["statistical_significance_claimed"] is False
    )
    assert len(comparison["skills"]) == len(e.skills)
    assert (
        e.db.execute(
            "select * from app_private.assessments where id=%s", (e.assessment,)
        ).fetchone()
        == initial
    )
    families = e.db.execute(
        "select e.family_key,count(*) as n from app_private.question_exposures e where "
        "user_id=%s and kind='ASSESSMENT' group by e.family_key",
        (e.user,),
    ).fetchall()
    assert all(r["n"] == 1 for r in families)


def test_full_backend_loop_adjustment_requires_confirmation_and_preserves_history(env):
    e = env
    plan = confirmed_plan(e)
    study(e, plan)
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    e.learning.practice.answer(e.user, item["id"], "A", uuid4())
    reassess = e.service.start(e.user, e.goal, uuid4(), "REASSESS", e.assessment)
    for _ in range(2):
        reassess = e.service.answer(
            e.user, reassess.id, reassess.current_item.item_id, "A", uuid4()
        )
    assert reassess.status == "COMPLETED"
    milestone = next(t for t in plan["tasks"] if t["task_type"] == "REASSESS")
    e.learning.complete_task(e.user, milestone["id"], uuid4())
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_adjustment(e.user, plan["id"], reassess.id, uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    revision = e.learning.materialize(e.user, job.id, uuid4())
    assert revision["status"] == "DRAFT" and revision["parent_plan_id"] == plan["id"]
    assert e.learning.active(e.user, e.goal)["id"] == plan["id"]
    assert [t["status"] for t in revision["tasks"][:2]] == ["COMPLETED", "COMPLETED"]
    active = e.learning.transition(e.user, revision["id"], "confirm", uuid4())
    assert (
        active["status"] == "ACTIVE"
        and e.learning.get(e.user, plan["id"])["status"] == "SUPERSEDED"
    )
    assert len(e.learning.history(e.user, e.goal)) == 2
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.learning_plans where goal_id=%s and "
            "status='ACTIVE'",
            (e.goal,),
        )
        == 1
    )


def test_reassessment_gacat_restore_and_independent_exclusions(env):
    from adaptive_fixture import install_adaptive

    e = env
    install_adaptive(e)
    before = e.db.scalar(
        "select count(*) as id from app_private.question_exposures where user_id=%s", (e.user,)
    )
    session = e.service.start(e.user, e.goal, uuid4(), "REASSESS", e.assessment)
    restored = e.service.get(e.user, session.id)
    assert restored.current_item == session.current_item and restored.answered_count == 0
    row = e.db.execute(
        "select scope_snapshot from app_private.assessments where id=%s", (session.id,)
    ).fetchone()
    assert row["scope_snapshot"]["policy"]["selection"] == "GACAT_V1"
    assert row["scope_snapshot"]["reassessment"]["prior_reset"] is True
    trace = e.db.execute(
        "select selection_trace from app_private.assessment_items where assessment_id=%s",
        (session.id,),
    ).fetchone()["selection_trace"]
    assert "GACAT" in json.dumps(trace)
    for _ in range(2):
        session = e.service.answer(e.user, session.id, session.current_item.item_id, "A", uuid4())
    assert session.status == "COMPLETED" and e.service.comparison(e.user, session.id)["comparable"]
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_exposures where user_id=%s", (e.user,)
        )
        == before + 2
    )


def test_invalid_baseline_and_insufficient_independent_pool_are_explicit(env):
    from app.assessment.repository import AssessmentError

    e = env
    with pytest.raises(AssessmentError, match="goal_not_found"):
        e.service.start(e.other, e.goal, uuid4(), "REASSESS", e.assessment)
    # A current goal owned by this learner but an unpublished result is never a baseline.
    e.db.execute(
        "update app_private.question_parameters set retired_at=clock_timestamp() where id=("
        "select ac.parameter_id from app_private.assessment_candidates ac join "
        "app_private.assessment_items i "
        "on i.assessment_id=ac.assessment_id and i.question_version_id=ac.question_version_id "
        "where i.assessment_id=%s and i.state='ANSWERED' limit 1)",
        (e.assessment,),
    )
    readiness = e.service.readiness(e.user, e.goal, "REASSESS", e.assessment)
    assert not readiness.ready and readiness.code == "baseline_evidence_unavailable"


def test_reassessment_never_reduces_required_pool(env):
    e = env
    e.db.execute(
        "update app_private.question_versions set retired_at=clock_timestamp() where id not in ("
        "select question_version_id from app_private.assessment_items where "
        "assessment_id=%s and state='ANSWERED')",
        (e.assessment,),
    )
    readiness = e.service.readiness(e.user, e.goal, "REASSESS", e.assessment)
    assert not readiness.ready and readiness.code == "candidate_pool_insufficient"


def test_practice_expiry_invalid_option_and_idor_are_transactional(env, monkeypatch):
    from datetime import timedelta

    from app.assessment.repository import AssessmentRepository

    e = env
    plan = confirmed_plan(e)
    study(e, plan)
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    with pytest.raises(LearningError, match="practice_item_not_found"):
        e.learning.practice.get(e.other, item["id"])
    with pytest.raises(LearningError, match="invalid_option"):
        e.learning.practice.answer(e.user, item["id"], "UNKNOWN", uuid4())
    original = AssessmentRepository.now
    monkeypatch.setattr(AssessmentRepository, "now", lambda c: original(c) + timedelta(days=2))
    key = uuid4()
    for _ in range(2):
        with pytest.raises(LearningError, match="practice_item_expired"):
            e.learning.practice.answer(e.user, item["id"], "A", key)
    assert e.db.execute(
        "select state,is_correct from app_private.practice_items where id=%s", (item["id"],)
    ).fetchone() == {"state": "VOID", "is_correct": None}
    assert e.learning.get(e.user, plan["id"])["tasks"][1]["progress"]["answered"] == 0


def test_release_requires_exact_content_and_cannot_be_forged_by_learner(env):
    from app.content.authoring_repository import ContentError
    from app.questions.schemas import PracticeReleaseRequest, ReviewRequest

    e = env
    plan = confirmed_plan(e)
    study(e, plan)
    job, _ = generated_practice(e, plan, release_candidate=False)
    q = e.questions_api.get(e.expert, job.id)
    submitted = e.questions_api.submit(e.expert, job.id, q.revision, uuid4())
    approved = e.questions_api.review(
        e.expert,
        job.id,
        ReviewRequest(
            expected_revision=submitted.revision,
            decision="APPROVE",
            reason="SYNTHETIC isolated review",
            rubric={"key_confirmed": True, "source_checked": True, "family_checked": True},
        ),
        uuid4(),
    )
    rubric = {
        "key_confirmed": True,
        "source_checked": True,
        "family_checked": True,
        "semantic_correctness_confirmed": True,
        "grounding_checked": True,
        "distractors_checked": True,
        "relevance": 4,
        "clarity": 4,
        "distractor_quality": 4,
    }
    request = PracticeReleaseRequest(
        expected_revision=approved.revision,
        expected_content_hash="0" * 64,
        reason="SYNTHETIC",
        rubric=rubric,
    )
    with pytest.raises(ContentError, match="practice_release_content_mismatch"):
        e.questions_api.release_practice(e.expert, job.id, request, uuid4())
    good = request.model_copy(update={"expected_content_hash": approved.content_hash})
    with pytest.raises(ContentError, match="expert_required"):
        e.questions_api.release_practice(e.user, job.id, good, uuid4())
    with e.learning_db.transaction(e.user, read_only=True) as c:
        assert (
            c.execute(
                "select app_private.practice_generation_status(%s) as value", (job.id,)
            ).fetchone()["value"]["practice_ready"]
            is False
        )


def test_reject_completion_and_locked_account_are_distinct_from_ability(env):
    e = env
    plan = make_plan(e)
    rejected = e.learning.transition(e.user, plan["id"], "reject", uuid4())
    assert rejected["status"] == "REJECTED" and e.learning.active(e.user, e.goal) is None
    with pytest.raises(LearningError, match="plan_not_draft"):
        e.learning.transition(e.user, plan["id"], "confirm", uuid4())
    active = confirmed_plan(e)
    with pytest.raises(LearningError, match="plan_tasks_incomplete"):
        e.learning.transition(e.user, active["id"], "complete", uuid4())
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    with pytest.raises(LearningError, match="forbidden"):
        e.learning.get(e.user, active["id"])


def test_carried_progress_cannot_be_forged_in_database(env):
    e = env
    plan = confirmed_plan(e)
    with pytest.raises(DatabaseUnavailable):
        with e.learning_db.transaction(e.user) as c:
            c.execute(
                "update app_private.learning_tasks set status='COMPLETED',"
                "completed_at=clock_timestamp() where id=%s",
                (plan["tasks"][1]["id"],),
            )
    assert e.learning.get(e.user, plan["id"])["tasks"][1]["status"] == "PENDING"


def test_http_full_learning_loop_uses_safe_typed_contracts(env):
    from ai_fixture import chunks, question
    from fastapi.testclient import TestClient
    from psycopg.types.json import Jsonb

    from app.core.settings import Settings
    from app.identity.dependencies import get_current_user
    from app.identity.principal import Principal
    from app.main import create_app

    e = env
    e.user = uuid4()
    e.db.execute(
        "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
        (e.user, Jsonb({"name": "SYNTHETIC HTTP learner"})),
    )
    e.goal = e.db.execute(
        "insert into app_private.learner_goals(user_id,framework_id) values(%s,%s) returning id",
        (e.user, e.framework),
    ).fetchone()["id"]
    application = create_app(
        Settings(
            _env_file=None,
            database_url="",
            learning_database_url="",
            content_database_url="",
            assessment_database_url="",
            agents_database_url="",
            rag_database_url="",
            openai_api_key="",
            r2_endpoint="",
        )
    )
    application.state.learning_service = e.learning
    application.state.assessment_service = e.service
    application.state.ai_service = e.ai
    application.state.question_repository = e.questions_api
    actor = {"user": e.user}
    application.dependency_overrides[get_current_user] = lambda: Principal(
        actor["user"], uuid4(), None, None, None
    )
    with TestClient(application) as client:

        def post(path, body=None, status=200):
            response = client.post(
                "/v1" + path,
                json={} if body is None else body,
                headers={"Idempotency-Key": str(uuid4())},
            )
            assert response.status_code == status, response.text
            return response.json()

        session = post("/assessments", {"goal_id": str(e.goal), "mode": "INITIAL"}, 201)
        assert "correct_option" not in json.dumps(session)
        for _ in range(2):
            session = post(
                "/assessments/" + session["id"] + "/answers",
                {"item_id": session["current_item"]["item_id"], "option_id": "A"},
            )
        assert session["result_available"] is True
        e.assessment = session["id"]
        e.provider.outputs = [plan_output(e)]
        job = post(
            "/goals/" + str(e.goal) + "/learning-plan-jobs", {"assessment_id": e.assessment}, 202
        )
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        plan = post("/plans", {"ai_run_id": job["id"]}, 201)
        assert plan["status"] == "DRAFT" and "policy_snapshot" not in plan
        plan = post("/plans/" + plan["id"] + "/confirm")
        post("/tasks/" + plan["tasks"][0]["id"] + "/complete")
        e.provider.outputs = [question(e, chunks(e))]
        generation = post(
            "/tasks/" + plan["tasks"][1]["id"] + "/practice-generations",
            {"difficulty": "STANDARD"},
            202,
        )
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        assert (
            client.get("/v1/practice-generations/" + generation["id"]).json()["practice_ready"]
            is False
        )
        actor["user"] = e.expert
        q = client.get("/v1/admin/questions/" + generation["id"]).json()
        q = post("/admin/questions/" + q["id"] + "/submit", {"expected_revision": q["revision"]})
        q = post(
            "/admin/questions/" + q["id"] + "/reviews",
            {
                "expected_revision": q["revision"],
                "decision": "APPROVE",
                "reason": "SYNTHETIC HTTP fixture review only",
                "rubric": {"key_confirmed": True, "source_checked": True, "family_checked": True},
            },
        )
        post(
            "/admin/questions/" + q["id"] + "/practice-release",
            {
                "expected_revision": q["revision"],
                "expected_content_hash": q["content_hash"],
                "reason": "SYNTHETIC HTTP semantic review fixture only",
                "rubric": {
                    "key_confirmed": True,
                    "source_checked": True,
                    "family_checked": True,
                    "semantic_correctness_confirmed": True,
                    "grounding_checked": True,
                    "distractors_checked": True,
                    "relevance": 4,
                    "clarity": 4,
                    "distractor_quality": 4,
                },
            },
        )
        actor["user"] = e.user
        assert (
            client.get("/v1/practice-generations/" + generation["id"]).json()["practice_ready"]
            is True
        )
        item = post("/practice-items", {"task_id": plan["tasks"][1]["id"]}, 201)
        assert item["feedback"] is None and "correct_option" not in json.dumps(item)
        answer = post("/practice-items/" + item["id"] + "/answer", {"option_id": "A"})
        assert (
            answer["feedback"]["ability_updated"] is False
            and answer["feedback"]["is_correct"] is True
        )
        re = post(
            "/assessments",
            {"goal_id": str(e.goal), "mode": "REASSESS", "baseline_id": e.assessment},
            201,
        )
        for _ in range(2):
            re = post(
                "/assessments/" + re["id"] + "/answers",
                {"item_id": re["current_item"]["item_id"], "option_id": "A"},
            )
        comparison = client.get("/v1/assessments/" + re["id"] + "/comparison")
        assert (
            comparison.status_code == 200
            and comparison.json()["statistical_significance_claimed"] is False
        )
        post("/tasks/" + plan["tasks"][-1]["id"] + "/complete")
        e.provider.outputs = [plan_output(e)]
        adjustment = post("/plans/" + plan["id"] + "/adjustments", {"assessment_id": re["id"]}, 202)
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        draft = post("/plans", {"ai_run_id": adjustment["id"]}, 201)
        assert client.get("/v1/goals/" + str(e.goal) + "/active-plan").json()["id"] == plan["id"]
        new = post("/plans/" + draft["id"] + "/confirm")
        assert new["status"] == "ACTIVE" and new["parent_plan_id"] == plan["id"]
        assert new["tasks"][1]["progress"]["answered"] == 1
        assert client.get("/v1/plans/" + plan["id"]).json()["status"] == "SUPERSEDED"

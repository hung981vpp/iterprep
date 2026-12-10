"""Production SQL/capability integration with fake provider and isolated PGlite."""

import json
from uuid import uuid4

import psycopg
import pytest
from ai_fixture import chunks, question, request, setup_ai, source
from pg_support import Bridge, Database

from app.agents.provider import ProviderError
from app.agents.service import AIError
from app.core.database import DatabaseUnavailable
from app.rag.service import RAGError


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield setup_ai(db, lambda d, role="tn_assessment": Database(d, role))
    finally:
        db.close()


def test_source_ingestion_replay_activation_and_scoped_cosine_retrieval(env):
    e = env
    result, body, key = source(e, activate=False)
    assert result["status"] == "READY"
    count = e.db.scalar("select count(*) as id from app_private.source_chunks")
    assert e.rag.ingest(e.expert, body, key) == result
    assert e.db.scalar("select count(*) as id from app_private.source_chunks") == count
    from app.learning.context import build_context

    with e.agents_db.transaction(e.user) as c:
        ctx = build_context(c, e.user, e.goal, e.assessment)
    assert e.ai.retrieval.retrieve(e.user, ctx, str(e.skills[0]), "Objects", e.policy)[0] == []
    e.rag.activate(e.expert, result["id"])
    found, usage = e.ai.retrieval.retrieve(e.user, ctx, str(e.skills[0]), "Objects", e.policy)
    assert found and usage["embedding_tokens"] > 0
    assert all(
        x["source_version_id"] == result["id"] and x["locator"] and x["text_hash"] for x in found
    )
    assert not e.ai.retrieval.retrieve(
        e.user, ctx | {"framework_id": str(uuid4())}, str(e.skills[0]), "Objects", e.policy
    )[0]
    with pytest.raises((DatabaseUnavailable, RAGError)):
        e.rag.ingest(e.user, body, uuid4())


def test_generate_candidate_job_replay_lease_and_safe_projection(env):
    e = env
    source(e)
    refs = chunks(e)
    e.provider.outputs = [question(e, refs)]
    key = uuid4()
    job = e.ai.create(e.user, request(e), key)
    assert job.status == "QUEUED" and e.ai.create(e.user, request(e), key) == job
    before = e.db.execute(
        "select * from app_private.assessment_skill_states order by skill_id"
    ).fetchall()
    done = e.ai.work_once(e.user)
    assert done.status == "SUCCEEDED" and done.result["practice_ready"] is False
    candidate = e.db.execute(
        "select * from app_private.question_versions where ai_run_id=%s", (job.id,)
    ).fetchone()
    assert candidate["origin"] == "AI" and str(candidate["ai_run_id"]) == job.id
    assert (
        candidate["validation_status"] == candidate["review_status"] == "DRAFT"
        and candidate["difficulty_hint"] is None
    )
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_parameters where "
            "question_version_id=%s",
            (candidate["id"],),
        )
        == 0
    )
    assert e.ai.work_once(e.user) is None and e.ai.create(e.user, request(e), key) == job
    assert (
        e.db.execute(
            "select * from app_private.assessment_skill_states order by skill_id"
        ).fetchall()
        == before
    )
    text = json.dumps(done.model_dump())
    for secret in (
        "correct_option",
        "explanation",
        "candidate",
        "theta",
        "posterior",
        "lease_token",
        "reserved_budget",
    ):
        assert secret not in text
    with pytest.raises(AIError, match="ai_run_not_found"):
        e.ai.get(e.other, job.id)
    payload = next(x["payload"] for x in e.provider.calls if x["operation"] == "generate")
    raw = json.dumps(payload)
    assert (
        str(e.user) not in raw
        and str(e.goal) not in raw
        and "correct_option" not in raw
        and "log_weights" not in raw
    )


def test_plan_draft_only_and_fallback_resources(env):
    e = env
    source(e)
    refs = chunks(e)
    tasks = [
        {
            "skill_id": str(k),
            "task_type": "STUDY",
            "title": "SYNTHETIC study",
            "content": "Read and reflect",
            "reason": "Published gap",
            "completion_criteria": "Summarize concept",
            "source_ids": [refs[0]["chunk_id"]],
        }
        for k in e.skills
    ]
    e.provider.outputs = [{"schema_version": 1, "summary": "SYNTHETIC draft", "tasks": tasks}]
    e.ai.create(e.user, request(e, "PLAN"), uuid4())
    done = e.ai.work_once(e.user)
    assert done.status == "SUCCEEDED" and done.result["status"] == "DRAFT"
    assert e.db.scalar("select count(*) as id from app_private.learning_plans") == 0
    e.provider.errors = [
        ProviderError("provider_timeout", True),
        ProviderError("provider_rate_limit", True),
    ]
    e.ai.create(e.user, request(e), uuid4())
    done = e.ai.work_once(e.user)
    assert done.status == "FALLBACK" and done.result["personalized"] is False
    assert (
        e.db.scalar("select count(*) as id from app_private.question_versions where origin='AI'")
        == 0
    )


def test_no_sources_fails_without_inventing_content(env):
    e = env
    e.ai.create(e.user, request(e), uuid4())
    done = e.ai.work_once(e.user)
    assert (
        done.status == "FAILED" and done.result is None and done.error_code == "no_relevant_sources"
    )
    assert not any(x["operation"] == "generate" for x in e.provider.calls)


def test_source_withdrawal_between_retrieval_and_commit_blocks_result(env):
    e = env
    result, _, _ = source(e)
    refs = chunks(e)
    job = e.ai.create(e.user, request(e), uuid4())
    claimed = e.ai.claim(e.user)
    e.db.execute(
        "update app_private.source_versions set status='RETIRED' where id=%s", (result["id"],)
    )
    done = e.ai.finalize(
        e.user,
        claimed,
        {
            "status": "SUCCEEDED",
            "output": question(e, refs),
            "sources": [x | {"skill_id": str(e.skills[0])} for x in refs],
            "usage": {},
        },
    )
    assert done.status == "FAILED" and done.error_code == "source_withdrawn"
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_versions where ai_run_id=%s", (job.id,)
        )
        == 0
    )


def test_invalid_output_retry_exhaustion_and_exact_duplicate_rejected(env):
    e = env
    source(e)
    refs = chunks(e)
    invalid = question(e, refs)
    invalid["correct_option"] = "X"
    e.provider.outputs = [invalid, invalid]
    e.ai.create(e.user, request(e), uuid4())
    done = e.ai.work_once(e.user)
    assert done.status == "FALLBACK"
    e.provider.outputs = [question(e, refs)]
    e.ai.create(e.user, request(e), uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    e.provider.outputs = [question(e, refs)]
    e.ai.create(e.user, request(e), uuid4())
    done = e.ai.work_once(e.user)
    assert done.status == "FAILED" and done.error_code == "duplicate_question"


def test_stale_worker_terminal_immutability_and_locked_owner(env):
    e = env
    e.ai.create(e.user, request(e), uuid4())
    claimed = e.ai.claim(e.user)
    with pytest.raises(AIError, match="stale_ai_lease"):
        e.ai.finalize(
            e.user,
            claimed | {"lease_token": uuid4()},
            {"status": "FAILED", "sources": [], "error": "test"},
        )
    done = e.ai.finalize(e.user, claimed, {"status": "FAILED", "sources": [], "error": "test"})
    with pytest.raises(AIError, match="stale_ai_lease"):
        e.ai.finalize(e.user, claimed, {"status": "FAILED"})
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    with pytest.raises(AIError, match="forbidden"):
        e.ai.get(e.user, done.id)


def test_missing_evidence_unknown_skill_and_idempotency_conflict(env):
    e = env
    bad = request(e).model_copy(update={"assessment_id": str(uuid4())})
    with pytest.raises(AIError, match="assessment_evidence_unavailable"):
        e.ai.create(e.user, bad, uuid4())
    with pytest.raises(AIError, match="unknown_skill"):
        e.ai.create(e.user, request(e).model_copy(update={"skill_id": str(uuid4())}), uuid4())
    key = uuid4()
    e.ai.create(e.user, request(e), key)
    with pytest.raises(AIError, match="idempotency_conflict"):
        e.ai.create(e.user, request(e).model_copy(update={"objective": "changed"}), key)


@pytest.mark.parametrize("case", ["dimension", "nan", "provider"])
def test_ingestion_failure_has_no_partial_chunks_and_retry_is_idempotent(env, monkeypatch, case):
    e = env
    original = e.provider.embed

    def fail(texts, **kwargs):
        if case == "provider":
            raise ProviderError("provider_timeout", True)
        return (
            [[1.0, 2.0] if case == "dimension" else [float("nan"), 1.0, 2.0] for _ in texts],
            {},
        )

    monkeypatch.setattr(e.provider, "embed", fail)
    from ai_fixture import source as create_source

    with pytest.raises((ValueError, ProviderError)):
        create_source(e, activate=False)
    row = e.db.execute("select * from app_private.source_versions").fetchone()
    assert (
        row["status"] == "FAILED"
        and e.db.scalar("select count(*) as id from app_private.source_chunks") == 0
    )
    monkeypatch.setattr(e.provider, "embed", original)


def test_chunk_tampering_blocks_activation_and_active_source_is_immutable(env):
    e = env
    result, _, _ = source(e, activate=False)
    e.db.execute(
        "update app_private.source_chunks set text_body='tampered' where source_version_id=%s",
        (result["id"],),
    )
    with pytest.raises(RAGError, match="chunk_manifest_invalid"):
        e.rag.activate(e.expert, result["id"])
    assert (
        e.db.execute(
            "select status from app_private.source_versions where id=%s", (result["id"],)
        ).fetchone()["status"]
        == "READY"
    )


def test_low_relevance_and_wrong_model_exclude_sources(env):
    e = env
    source(e)
    from app.learning.context import build_context

    with e.agents_db.transaction(e.user) as c:
        ctx = build_context(c, e.user, e.goal, e.assessment)
    assert (
        e.ai.retrieval.retrieve(
            e.user,
            ctx,
            str(e.skills[0]),
            "completely different",
            e.policy.model_copy(update={"min_similarity": 1.0}),
        )[0]
        == []
    )
    with pytest.raises(RAGError, match="embedding_registry_mismatch"):
        e.ai.retrieval.retrieve(
            e.user,
            ctx,
            str(e.skills[0]),
            "x",
            e.policy.model_copy(update={"embedding_model": "wrong"}),
        )


def test_worker_crash_expired_lease_recovery_and_stale_finalize(env):
    e = env
    job = e.ai.create(e.user, request(e), uuid4())
    old = e.ai.claim(e.user)
    assert e.ai.claim(e.user) is None
    e.db.execute(
        "update app_private.ai_runs set "
        "lease_until=clock_timestamp()-interval '1 second' where id=%s",
        (job.id,),
    )
    recovered = e.ai.claim(e.user)
    assert recovered["attempt_count"] == 2 and str(recovered["lease_token"]) != str(
        old["lease_token"]
    )
    with pytest.raises(AIError, match="stale_ai_lease"):
        e.ai.finalize(e.user, old, {"status": "FAILED"})
    e.db.execute(
        "update app_private.ai_runs set "
        "lease_until=clock_timestamp()-interval '1 second' where id=%s",
        (job.id,),
    )
    assert e.ai.claim(e.user) is None
    assert e.ai.get(e.user, job.id).status == "FAILED"


def test_window_quota_counts_terminal_jobs_separately_from_reservation():
    db = Bridge()
    try:
        e = setup_ai(db, lambda d, role="tn_assessment": Database(d, role), user_quota_units=1.0)
        e.ai.create(e.user, request(e), uuid4())
        claimed = e.ai.claim(e.user)
        e.ai.finalize(e.user, claimed, {"status": "FAILED", "error": "SYNTHETIC"})
        with pytest.raises(AIError, match="ai_budget_conflict"):
            e.ai.create(e.user, request(e), uuid4())
        assert db.scalar("select count(*) as id from app_private.ai_runs") == 1
    finally:
        db.close()


def test_finalize_audit_failure_rolls_back_candidate_and_terminal_result(env, monkeypatch):
    e = env
    source(e)
    refs = chunks(e)
    e.provider.outputs = [question(e, refs)]
    job = e.ai.create(e.user, request(e), uuid4())
    original = e.ai.audit

    def fail(c, user, identifier, action, metadata):
        if action == "ai.finalize":
            raise RuntimeError("SYNTHETIC audit failure")
        return original(c, user, identifier, action, metadata)

    monkeypatch.setattr(e.ai, "audit", fail)
    with pytest.raises(RuntimeError, match="SYNTHETIC audit failure"):
        e.ai.work_once(e.user)
    assert e.ai.get(e.user, job.id).status == "RUNNING"
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_versions where ai_run_id=%s", (job.id,)
        )
        == 0
    )


def test_direct_database_rls_and_candidate_cannot_enter_assessment(env):
    e = env
    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    job = e.ai.create(e.user, request(e), uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    with e.agents_db.transaction(e.other, read_only=True) as c:
        assert (
            c.execute("select id from app_private.ai_runs where id=%s", (job.id,)).fetchone()
            is None
        )
    for role in ("anon", "authenticated", "service_role"):
        assert (
            e.db.execute(
                "select has_function_privilege(%s,'app_private.persist_ai_can"
                "didate(uuid)','EXECUTE') as allowed",
                (role,),
            ).fetchone()["allowed"]
            is False
        )
    q = e.db.execute(
        "select * from app_private.question_versions where ai_run_id=%s", (job.id,)
    ).fetchone()
    from datetime import UTC, datetime

    from app.assessment.selection import eligible

    assert not eligible(
        q,
        {
            "activated_at": None,
            "retired_at": None,
            "kind": "PROVISIONAL",
            "scale_key": "synthetic-test-scale",
        },
        skill_ids={str(q["skill_id"])},
        level="FRESHER",
        technology="python",
        scale_key="synthetic-test-scale",
        parameter_kind="CALIBRATED",
        now=datetime.now(UTC),
        exposed_families=set(),
    )
    with pytest.raises(DatabaseUnavailable):
        with e.agents_db.transaction(e.user) as c:
            c.execute(
                "update app_private.skill_results set theta_hat=10 where assessment_id=%s",
                (e.assessment,),
            )


def test_withdrawal_after_terminal_preserves_history_but_withholds_read_result(env):
    e = env
    src, _, _ = source(e)
    e.provider.outputs = [question(e, chunks(e))]
    job = e.ai.create(e.user, request(e), uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    before = e.db.execute(
        "select result_ref from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()["result_ref"]
    e.db.execute(
        "update app_private.source_versions set status='RETIRED' where id=%s", (src["id"],)
    )
    projected = e.ai.get(e.user, job.id)
    assert (
        projected.status == "SUCCEEDED"
        and projected.result is None
        and projected.error_code == "source_withdrawn"
    )
    assert (
        e.db.execute(
            "select result_ref from app_private.ai_runs where id=%s", (job.id,)
        ).fetchone()["result_ref"]
        == before
    )


@pytest.mark.parametrize(
    "field,value",
    [("object_key", "sources/redirect"), ("checksum", "f" * 64), ("status", "DELETED")],
)
def test_activated_source_media_cannot_be_redirected_or_replaced(env, field, value):
    e = env
    src, _, _ = source(e)
    mid = e.db.execute(
        "select media_object_id from app_private.source_versions where id=%s", (src["id"],)
    ).fetchone()["media_object_id"]
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute(f"update app_private.media_objects set {field}=%s where id=%s", (value, mid))
    assert (
        e.db.execute(
            "select status from app_private.source_versions where id=%s", (src["id"],)
        ).fetchone()["status"]
        == "ACTIVE"
    )


def test_provider_absence_does_not_hide_owned_job_history(env):
    e = env
    job = e.ai.create(e.user, request(e), uuid4())
    e.ai.provider = None
    assert e.ai.get(e.user, job.id) == job
    with pytest.raises(AIError, match="ai_provider_unavailable"):
        e.ai.create(e.user, request(e), uuid4())


def test_context_reads_only_valid_existing_progress_without_measuring_ability(env):
    e = env
    from app.learning.context import build_context

    with e.agents_db.transaction(e.user) as c:
        before = build_context(c, e.user, e.goal, e.assessment)
    assert before["learning_progress"] == {}
    plan = e.db.execute(
        "insert into "
        "app_private.learning_plans(goal_id,based_on_assessment_id,ve"
        "rsion,summary) values(%s,%s,1,'SYNTHETIC existing plan') "
        "returning id",
        (e.goal, e.assessment),
    ).fetchone()["id"]
    e.db.execute(
        "insert into "
        "app_private.learning_tasks(plan_id,skill_id,position,task_ty"
        "pe,title,reason,criteria) values(%s,%s,1,'STUDY','SYNTHETIC "
        "study','SYNTHETIC goal','{}')",
        (plan, e.skills[0]),
    )
    e.db.execute(
        "update app_private.learning_plans set "
        "status='ACTIVE',confirmed_at=clock_timestamp() where id=%s",
        (plan,),
    )
    with e.agents_db.transaction(e.user) as c:
        after = build_context(c, e.user, e.goal, e.assessment)
    assert after["learning_progress"][str(e.skills[0])]["pending_tasks"] == 1
    assert after["skills"] == before["skills"]


def test_failed_ingestion_same_receipt_retries_without_duplicate_chunks(env, monkeypatch):
    e = env
    _, body, _ = source(e, activate=False)
    key = uuid4()
    before = e.db.scalar("select count(*) as id from app_private.source_chunks")
    original = e.provider.embed

    def fail(*args, **kwargs):
        raise ProviderError("provider_timeout", True)

    monkeypatch.setattr(e.provider, "embed", fail)
    with pytest.raises(ProviderError):
        e.rag.ingest(e.expert, body, key)
    assert e.db.scalar("select count(*) as id from app_private.source_chunks") == before
    monkeypatch.setattr(e.provider, "embed", original)
    retried = e.rag.ingest(e.expert, body, key)
    assert retried["status"] == "READY"
    assert e.rag.ingest(e.expert, body, key) == retried
    assert e.db.scalar("select count(*) as id from app_private.source_chunks") == 2 * before


@pytest.mark.parametrize("when", ["claim", "execution"])
@pytest.mark.parametrize(
    "change,reason",
    [
        ("policy", "ai_configuration_missing"),
        ("evidence", "assessment_evidence_unavailable"),
        ("goal", "context_goal_unavailable"),
        ("context", "context_changed"),
    ],
)
def test_invalid_job_never_calls_provider(env, monkeypatch, when, change, reason):
    e = env
    job = e.ai.create(e.user, request(e), uuid4())

    def revoke():
        if change == "policy":
            e.db.execute(
                "update app_private.operation_configs set status='RETIRED' where id=%s",
                (e.operation_config,),
            )
        elif change == "evidence":
            e.db.execute(
                "update app_private.question_parameters set retired_at=clock_timestamp() "
                "where id=(select ac.parameter_id from app_private.assessment_candidates ac "
                "join app_private.assessment_items i on i.assessment_id=ac.assessment_id "
                "and i.question_version_id=ac.question_version_id "
                "where i.assessment_id=%s and i.state='ANSWERED' limit 1)",
                (e.assessment,),
            )
        elif change == "goal":
            e.db.execute(
                "update app_private.learner_goals set is_current=false where id=%s", (e.goal,)
            )
        else:
            plan = e.db.execute(
                "insert into "
                "app_private.learning_plans(goal_id,based_on_assessment_id,version,summary) "
                "values(%s,%s,1,'SYNTHETIC context change') returning id",
                (e.goal, e.assessment),
            ).fetchone()["id"]
            e.db.execute(
                "insert into app_private.learning_tasks(plan_id,skill_id,position,task_type,"
                "title,reason,criteria) values(%s,%s,1,'STUDY','SYNTHETIC','SYNTHETIC','{}')",
                (plan, e.skills[0]),
            )
            e.db.execute(
                "update app_private.learning_plans set status='ACTIVE',"
                "confirmed_at=clock_timestamp() where id=%s",
                (plan,),
            )

    if when == "claim":
        revoke()
    else:
        original = e.ai.claim

        def claim(user):
            value = original(user)
            if value is not None:
                revoke()
            return value

        monkeypatch.setattr(e.ai, "claim", claim)
    e.ai.work_once(e.user)
    row = e.db.execute(
        "select status,error_code from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()
    assert row == {"status": "FAILED", "error_code": reason}
    assert e.provider.calls == []
    assert e.ai.work_once(e.user) is None


def test_retired_policy_hides_current_draft_without_mutating_history(env):
    e = env
    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    job = e.ai.create(e.user, request(e), uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    before = e.db.execute("select * from app_private.ai_runs where id=%s", (job.id,)).fetchone()
    e.db.execute(
        "update app_private.operation_configs set status='RETIRED' where id=%s",
        (e.operation_config,),
    )
    current = e.ai.get(e.user, job.id)
    assert current.status == "SUCCEEDED" and current.result is None
    assert current.error_code == "ai_configuration_missing"
    assert (
        e.db.execute("select * from app_private.ai_runs where id=%s", (job.id,)).fetchone()
        == before
    )


def test_sink_known_duplicate_terminalizes_but_other_errors_rollback(env, monkeypatch):
    e = env
    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    job = e.ai.create(e.user, request(e), uuid4())
    # Simulate another committed author arriving after the service's precheck.
    original = e.db.execute

    def duplicate(sql, params=()):
        if "select app_private.persist_ai_candidate" in sql:
            return original("select null::uuid as id")
        return original(sql, params)

    monkeypatch.setattr(e.db, "execute", duplicate)
    done = e.ai.work_once(e.user)
    assert done.status == "FAILED" and done.error_code == "duplicate_question"
    row = e.db.execute(
        "select usage_data,result_ref from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()
    assert row["result_ref"] is None and row["usage_data"]["output_tokens"] == 20
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_versions where ai_run_id=%s", (job.id,)
        )
        == 0
    )
    assert len([x for x in e.provider.calls if x["operation"] == "generate"]) == 1
    assert e.ai.work_once(e.user) is None


def test_content_author_cannot_duplicate_committed_ai_candidate(env):
    e = env
    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    job = e.ai.create(e.user, request(e), uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    with pytest.raises(psycopg.errors.CheckViolation, match="Exact duplicate of AI candidate"):
        e.db.execute(
            "insert into "
            "app_private.question_versions(question_key,version,family_key,skill_id,level,"
            "technologies,kind,origin,stem,options,correct_option,explanation,"
            "content_hash,created_by) "
            "select "
            "gen_random_uuid(),1,gen_random_uuid(),skill_id,level,technologies,kind,'EXPERT',"
            "stem,options,correct_option,explanation,content_hash,%s "
            "from app_private.question_versions where id=%s",
            (e.expert, job.id),
        )


def test_config_replacement_does_not_hot_swap_pinned_job(env):
    e = env
    job = e.ai.create(e.user, request(e), uuid4())
    e.db.execute(
        "update app_private.operation_configs set status='RETIRED' where id=%s",
        (e.operation_config,),
    )
    replacement = e.db.execute(
        "insert into app_private.operation_configs(version,settings,created_by) "
        "select version+1,settings,created_by from app_private.operation_configs where "
        "id=%s returning id",
        (e.operation_config,),
    ).fetchone()["id"]
    e.db.execute(
        "update app_private.operation_configs set status='ACTIVE' where id=%s", (replacement,)
    )
    assert e.ai.work_once(e.user) is None and e.provider.calls == []
    assert e.ai.get(e.user, job.id).error_code == "configuration_changed"
    stored = e.db.execute(
        "select model_config from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()
    assert stored["model_config"]["config_id"] == str(e.operation_config)


def test_locked_owner_does_not_reach_external_execution(env):
    e = env
    e.ai.create(e.user, request(e), uuid4())
    e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    with pytest.raises(AIError, match="forbidden"):
        e.ai.work_once(e.user)
    assert e.provider.calls == []


@pytest.mark.parametrize("failure", ["sink_invariant", "duplicate_audit"])
def test_only_known_duplicate_is_recoverable_not_database_or_audit_failure(
    env, monkeypatch, failure
):
    e = env
    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    job = e.ai.create(e.user, request(e), uuid4())
    original_execute, original_audit = e.db.execute, e.ai.audit

    def execute(sql, params=()):
        if "select app_private.persist_ai_candidate" in sql:
            if failure == "sink_invariant":
                raise psycopg.errors.CheckViolation("SYNTHETIC unrelated sink invariant")
            return original_execute("select null::uuid as id")
        return original_execute(sql, params)

    def audit(c, user, identifier, action, metadata):
        if action == "ai.finalize":
            raise RuntimeError("SYNTHETIC duplicate audit failure")
        original_audit(c, user, identifier, action, metadata)

    monkeypatch.setattr(e.db, "execute", execute)
    monkeypatch.setattr(e.ai, "audit", audit)
    with pytest.raises(DatabaseUnavailable if failure == "sink_invariant" else RuntimeError):
        e.ai.work_once(e.user)
    stored = e.db.execute(
        "select status,result_ref,usage_data from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()
    assert stored["status"] == "RUNNING" and stored["result_ref"] is None
    assert stored["usage_data"] is None
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.audit_events "
            "where entity_id=%s and action='ai.finalize'",
            (job.id,),
        )
        == 0
    )


def test_execution_preflight_rechecks_embedding_registry(env, monkeypatch):
    e = env
    job = e.ai.create(e.user, request(e), uuid4())
    original_claim, original_execute = e.ai.claim, e.db.execute

    def claim(user):
        row = original_claim(user)

        def registry(sql, params=()):
            if "select * from app_private.embedding_models" in sql:
                return original_execute(
                    "select 'mismatched-registry-name' as model_name,"
                    "3 as dimensions,'fake' as provider"
                )
            return original_execute(sql, params)

        monkeypatch.setattr(e.db, "execute", registry)
        return row

    monkeypatch.setattr(e.ai, "claim", claim)
    done = e.ai.work_once(e.user)
    assert done.id == job.id and done.status == "FAILED"
    assert done.error_code == "embedding_registry_mismatch" and e.provider.calls == []

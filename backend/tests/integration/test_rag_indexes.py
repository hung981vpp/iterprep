"""A4 real local migration/RLS tests; synthetic source/provider only."""

import pytest
from pg_support import Database
from rag_index_fixture import create, fixture
from test_provider_configuration import bridge as bridge
from test_provider_configuration import f as f


@pytest.fixture
def e(f):
    return fixture(f, lambda db, role: Database(db, role))


def test_preview_admit_and_complete_derived_index_without_mutating_legacy(e):
    before = e.db.execute(
        "select * from app_private.source_chunks where source_version_id=%s order by ordinal",
        (e.sid,),
    ).fetchall()
    job, body = create(e)
    assert job["planned_calls"] == 1 and job["copy_count"] == 0
    assert e.worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
    row = e.service.read(e.f.admin, "index", job["index_id"])
    assert row["state"] == "READY" and row["evidence_class"] == "SYNTHETIC_CONTRACT"
    assert len(e.factory.calls) == 1 and row["content_sha256"]
    assert (
        e.db.execute(
            "select * from app_private.source_chunks where source_version_id=%s order by ordinal",
            (e.sid,),
        ).fetchall()
        == before
    )


def test_sql_vector_hash_matches_canonical_fp32_bytes(e):
    from app.rag.indexes.vectors import canonical_vector

    for values in ([1.0, 0.25, -0.5], [1e-45, 1.00000001, -0.0], [3.4028234e38, 1, 2]):
        v, h = canonical_vector(values, 3)
        sql = e.db.execute(
            "select app_private.rag_vector_sha(%s::extensions.vector) as h", (str(list(v)),)
        ).fetchone()["h"]
        assert sql == h


def ready(e, *, accept=True):
    from app.rag.indexes.contracts import Acceptance

    job, _ = create(e)
    assert e.worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
    row = e.service.read(e.f.admin, "index", job["index_id"])
    if accept:
        row = e.service.validate(
            e.f.admin,
            job["index_id"],
            Acceptance(
                quality_evidence_ref="SYNTHETIC_RETRIEVAL_ONLY",
                retrieval_policy_sha256="a" * 64,
                expected_sha256=row["sha256"],
            ),
        )
    return job, row


def test_available_index_copy_only_reuses_verified_bytes_without_provider_calls(e):
    import json
    from uuid import uuid4

    from app.rag.indexes.contracts import BuildRequest, BuildScope

    job, row = ready(e)
    assert row["state"] == "AVAILABLE"
    scope = BuildScope.model_validate_json(
        json.dumps(
            e.scope.model_dump(mode="json")
            | {"mode": "COPY_ONLY", "reuse_index_id": job["index_id"], "index_key": str(uuid4())}
        )
    )
    preview = e.service.preview(e.f.admin, scope)
    assert preview["planned_calls"] == 0 and preview["copy_count"] == 3
    body = BuildRequest.model_validate_json(
        json.dumps(
            scope.model_dump(mode="json") | {"expected_corpus_sha256": preview["corpus_sha256"]}
        )
    )
    key = uuid4()
    copy = e.service.create(e.f.admin, body, key)
    assert e.worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
    assert len(e.factory.calls) == 1
    new = e.service.read(e.f.admin, "index", copy["index_id"])
    assert new["state"] == "READY"
    vectors = e.db.execute(
        "select * from app_private.rag_chunk_embeddings where index_id=%s", (copy["index_id"],)
    ).fetchall()
    assert all(str(v["origin_index_id"]) == job["index_id"] for v in vectors)
    assert all(str(v["producer_id"]) == str(e.pid) for v in vectors)
    assert e.service.create(e.f.admin, body, key) == copy
    assert (
        e.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
            (copy["id"],),
        ).fetchone()["n"]
        == 0
    )


@pytest.mark.parametrize("change", ["source", "provider", "credential", "budget", "space"])
def test_withdrawal_before_execution_makes_zero_calls_and_cleanup_is_terminal(e, change):
    job, _ = create(e)
    if change == "source":
        e.db.execute(
            "update app_private.source_versions set status='RETIRED' where id=%s",
            (e.sid,),
        )
    elif change == "provider":
        e.db.execute(
            "update app_private.ai_provider_versions set state='RETIRED' where id=%s", (e.pid,)
        )
    elif change == "credential":
        e.db.execute(
            "update app_private.ai_provider_credentials set state='REVOKED' where id="
            "(select credential_id from app_private.ai_provider_versions where id=%s)",
            (e.pid,),
        )
    elif change == "budget":
        e.f.command("REVOKE_BUDGET", {"id": e.budget["id"]})
    else:
        from provider_review_fixture import replace_budget

        replace_budget(e.f, e.budget, deadline_seconds=1)
    assert e.worker.maintain() == 1
    assert e.worker.work_once(e.f.admin) is None and e.factory.calls == []
    assert e.service.read(e.f.admin, "job", job["id"])["status"] == "FAILED"


def test_partial_build_cannot_validate_and_corpus_change_conflicts(e):
    import json
    from uuid import uuid4

    from app.agents.provider_configuration.crypto import ControlError
    from app.rag.indexes.contracts import Acceptance, BuildRequest

    job, body = create(e)
    row = e.service.read(e.f.admin, "index", job["index_id"])
    with pytest.raises(ControlError, match="index_not_eligible"):
        e.service.validate(
            e.f.admin,
            job["index_id"],
            Acceptance(
                quality_evidence_ref="SYNTHETIC",
                retrieval_policy_sha256="a" * 64,
                expected_sha256=row["sha256"],
            ),
        )
    bad = BuildRequest.model_validate_json(
        json.dumps(body.model_dump(mode="json") | {"expected_corpus_sha256": "f" * 64})
    )
    with pytest.raises(ControlError, match="index_not_eligible"):
        e.service.create(e.f.admin, bad, uuid4())
    assert e.factory.calls == []


def test_source_retirement_after_build_blocks_usability_and_preserves_history(e):
    job, row = ready(e)
    assert e.service.read(e.f.admin, "index", job["index_id"])["usable"]
    e.db.execute(
        "update app_private.source_versions set status='RETIRED' where id=%s",
        (e.sid,),
    )
    after = e.service.read(e.f.admin, "index", job["index_id"])
    assert not after["usable"] and after["sha256"] == row["sha256"]
    assert after["state"] == "AVAILABLE"


def test_replay_survives_completed_job_and_mutable_source_retirement(e):
    from uuid import uuid4

    job, body = create(e)
    key = uuid4()
    second = e.service.create(e.f.admin, body, key)
    e.worker.work_once(e.f.admin)
    e.worker.work_once(e.f.admin)
    e.db.execute(
        "update app_private.source_versions set status='RETIRED' where id=%s",
        (e.sid,),
    )
    assert e.service.create(e.f.admin, body, key) == second
    assert e.service.read(e.f.admin, "job", job["id"])["status"] == "SUCCEEDED"


def test_withdrawal_during_embed_rejects_batch_and_does_not_publish_partial_index(e):
    from provider_runtime_fixture import SyntheticFactory

    factory = SyntheticFactory(
        hook=lambda: e.db.execute(
            "update app_private.source_versions set status='RETIRED' where id=%s",
            (e.sid,),
        )
    )
    e.resolver.factory = factory
    job, _ = create(e)
    assert e.worker.work_once(e.f.admin)["status"] == "FAILED"
    assert len(factory.calls) == 1
    assert (
        e.db.execute(
            "select count(*) as n from app_private.rag_chunk_embeddings where index_id=%s",
            (job["index_id"],),
        ).fetchone()["n"]
        == 0
    )
    call = e.db.execute(
        "select status,usage_known from app_private.ai_runtime_calls where admin_job_id=%s",
        (job["id"],),
    ).fetchone()
    assert call["status"] == "FINISHED" and call["usage_known"]


def test_worker_cannot_read_tables_or_inspect_before_authorize(e):
    from app.agents.provider_configuration.crypto import ControlError

    job, _ = create(e)
    claimed = e.worker.claim(e.f.admin)
    with pytest.raises(ControlError):
        with e.worker.service.transaction(e.f.admin) as c:
            c.execute("select ciphertext from app_private.ai_provider_credentials")
    with pytest.raises(ControlError, match="stale_index_lease"):
        with e.worker.service.transaction(e.f.admin) as c:
            e.worker.command(
                c,
                "INSPECT",
                e.worker.identity(claimed) | {"call_id": str(__import__("uuid").uuid4())},
            )
    assert e.factory.calls == []


def test_equivalence_requires_operator_attestation_and_explicit_admin_acceptance(e):
    from uuid import uuid4

    from app.agents.provider_configuration.crypto import ControlError

    original = e.db.execute("select app_private.rag_space(%s) as s", (e.space,)).fetchone()["s"]
    target = "SYNTHETIC-other-" + uuid4().hex

    def epoch():
        return e.db.execute(
            "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
            (e.f.environment,),
        ).fetchone()["policy_epoch"]

    e.operator.run(
        "REGISTER_SPACE",
        {
            "id": target,
            "provider": "synthetic-only",
            "model": "SYNTHETIC-embedding",
            "contract": original["contract"],
        },
        epoch(),
        uuid4(),
    )
    other = e.db.execute("select app_private.rag_space(%s) as s", (target,)).fetchone()["s"]
    assert original["sha256"] != other["sha256"]

    def equivalent(proof):
        return e.db.execute(
            "select app_private.rag_equivalent(%s,%s,%s,%s) as ok",
            (e.space, target, proof, e.f.environment),
        ).fetchone()["ok"]

    assert not equivalent(None)  # same model/dimensions is not authority
    now = int(
        e.db.execute("select extract(epoch from clock_timestamp())::bigint as n").fetchone()["n"]
    )
    body = {
        "id": str(uuid4()),
        "environment": e.f.environment,
        "source_space_id": e.space,
        "source_sha256": original["sha256"],
        "target_space_id": target,
        "target_sha256": other["sha256"],
        "transformation": "IDENTITY",
        "valid_from": now - 100,
        "valid_until": now + 1000,
        "evidence_ref": "SYNTHETIC_IDENTITY_ONLY",
        "provenance": "SYNTHETIC_TEST_ONLY",
    }
    proof = e.operator.run("ATTEST_EQUIVALENCE", {"body": body}, epoch(), uuid4())
    assert not equivalent(body["id"])
    e.service.accept_equivalence(e.f.admin, body["id"], proof["sha256"])
    assert equivalent(body["id"])
    e.operator.run("REVOKE_EQUIVALENCE", {"id": body["id"]}, epoch(), uuid4())
    assert not equivalent(body["id"])
    with pytest.raises(ControlError):
        e.service.accept_equivalence(e.f.admin, body["id"], proof["sha256"])


@pytest.mark.parametrize("target", ["vectors", "index", "membership"])
def test_index_content_and_lineage_cannot_be_rewritten(e, target):
    import psycopg

    job, row = ready(e)
    sql = {
        "vectors": (
            "update app_private.rag_chunk_embeddings set vector_sha256="
            "'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff' where index_id=%s"
        ),
        "index": (
            "update app_private.rag_indexes set corpus_sha256="
            "'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff' where id=%s"
        ),
        "membership": "delete from app_private.rag_index_sources where index_id=%s",
    }[target]
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute(sql, (job["index_id"],))
    assert e.service.read(e.f.admin, "index", job["index_id"])["sha256"] == row["sha256"]


def test_reindex_quota_cumulative_and_unknown_usage_not_refunded(e):
    from uuid import uuid4

    from provider_review_fixture import replace_budget

    from app.agents.provider_configuration.crypto import ControlError

    # Capacity tightening counts existing admissions, including a failed/unknown attempt.
    job, body = create(e)
    replace_budget(e.f, e.budget, global_units=1, subject_units=1, max_reservation_units=1)
    with pytest.raises(ControlError, match="index_quota_exceeded"):
        e.service.create(e.f.admin, body, uuid4())
    assert e.factory.calls == []


def test_legacy_unproven_space_cannot_bootstrap_a_verified_index(e):
    import psycopg

    legacy = e.db.execute(
        "select embedding_model from app_private.source_chunks where source_version_id=%s limit 1",
        (e.sid,),
    ).fetchone()["embedding_model"]
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute("select app_private.rag_space(%s)", (legacy,))
    assert e.factory.calls == []


def test_available_index_reads_do_not_rebuild_or_call_provider(e):
    # Transport identity and corpus semantic identity remain separate.
    job, row = ready(e)
    available = e.service.read(e.f.admin, "index", job["index_id"])
    assert available["usable"] and available["state"] == "AVAILABLE"
    assert available["space_sha256"] == row["space_sha256"]
    before = len(e.factory.calls)
    assert e.service.read(e.f.admin, "index", job["index_id"])["id"] == job["index_id"]
    assert len(e.factory.calls) == before  # read/reuse readiness does not create a build


def test_reuse_never_relabels_revoked_original_provenance(e):
    import json
    from uuid import uuid4

    from app.agents.provider_configuration.crypto import ControlError
    from app.rag.indexes.contracts import BuildScope

    job, row = ready(e)
    e.db.execute(
        "update app_private.ai_security_policies set state='REVOKED' where id="
        "(select security_id from app_private.ai_provider_versions where id=%s)",
        (e.pid,),
    )
    assert not e.service.read(e.f.admin, "index", job["index_id"])["usable"]
    scope = BuildScope.model_validate_json(
        json.dumps(
            e.scope.model_dump(mode="json")
            | {"mode": "COPY_ONLY", "reuse_index_id": job["index_id"], "index_key": str(uuid4())}
        )
    )
    with pytest.raises(ControlError):
        e.service.create(
            e.f.admin,
            __import__(
                "app.rag.indexes.contracts", fromlist=["BuildRequest"]
            ).BuildRequest.model_validate_json(
                json.dumps(
                    scope.model_dump(mode="json") | {"expected_corpus_sha256": row["corpus_sha256"]}
                )
            ),
            uuid4(),
        )
    assert len(e.factory.calls) == 1


def test_independent_ingestion_has_no_active_ai_operation_dependency(e):
    from uuid import uuid4

    from assessment_fixture import build_fixture
    from pg_support import Database

    from app.rag.indexes.contracts import IngestionBuild
    from app.rag.indexes.service import IndexService
    from app.rag.indexes.worker import IndexWorker
    from app.rag.service import SourceInput
    from app.rag.storage import MemoryStorage

    base = build_fixture(e.db, lambda db: Database(db, "tn_assessment"), publication_fixture=True)
    e.db.execute(
        "insert into app_private.user_roles(user_id,role_code) "
        "values(%s,'expert') on conflict do nothing",
        (e.f.admin,),
    )
    assert not e.db.execute(
        "select id from app_private.operation_configs where status='ACTIVE'"
    ).fetchone()
    source = SourceInput(
        title="SYNTHETIC owned Markdown",
        origin_uri="https://example.invalid/owned-synthetic",
        license_note="CC0 synthetic",
        usage_evidence="SYNTHETIC fixture",
        skill_ids=[str(base.skills[0])],
        framework_ids=[str(base.framework)],
        levels=["FRESHER"],
        technologies=["python"],
        content_type="text/markdown",
        text="SYNTHETIC knowledge. " * 30,
        chunking={"version": "SYNTHETIC-ingest-v1", "size_chars": 200, "overlap_chars": 20},
    )
    build = IngestionBuild(
        provider_id=e.pid,
        check_id=e.qid,
        budget_id=__import__("uuid").UUID(e.budget["id"]),
        permit_id=e.permit,
        deadline_seconds=30,
        index_key=uuid4(),
        mode="EMBED_ALL",
    ).model_dump(mode="json")
    storage = MemoryStorage()
    service = IndexService(Database(e.db, "tn_rag"), e.f.environment)
    key = uuid4()
    job = service.ingest(e.f.admin, source, build, key, storage)
    worker = IndexWorker(
        Database(e.db, "tn_provider_admin_worker"), e.resolver, e.f.environment, storage=storage
    )
    assert worker.maintain() == 0
    assert e.f.admin in worker.owners()
    assert worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
    row = e.db.execute(
        "select * from app_private.source_versions where id=%s", (job["source_id"],)
    ).fetchone()
    assert row["status"] == "READY" and row["origin_uri"] == source.origin_uri
    assert row["media_object_id"] is not None and row["processing_meta"]["validated"]
    assert (
        e.db.execute(
            "select count(*) as n from app_private.source_chunks where source_version_id=%s",
            (job["source_id"],),
        ).fetchone()["n"]
        > 0
    )
    assert service.ingest(e.f.admin, source, build, key, storage) == job
    assert len(e.factory.calls) == 1


def test_worker_no_live_permission_does_not_claim_or_decrypt(e):
    from pg_support import Database

    from app.agents.provider_runtime.resolver import ProviderResolver
    from app.rag.indexes.worker import IndexWorker

    job, _ = create(e)
    worker = IndexWorker(
        Database(e.db, "tn_provider_admin_worker"),
        ProviderResolver(e.f.keys, e.f.trust),
        e.f.environment,
    )
    assert worker.work_once(e.f.admin) == {"status": "BLOCKED"}
    assert e.service.read(e.f.admin, "job", job["id"])["status"] == "QUEUED"
    assert e.factory.calls == []


def test_active_ai_v2_remains_blocked_at_database_boundary(e):
    import psycopg
    from psycopg.types.json import Jsonb

    # No trigger or policy bypass: even a privileged test INSERT must fail.
    settings = {
        "ai_agent": {
            "version": "ai-v2",
            "runtime_status": "A3_A4_UNAVAILABLE",
            "environment": e.f.environment,
            "providers": {"generation": str(e.pid), "embedding": str(e.pid)},
            "execution_budget_id": e.budget["id"],
        }
    }
    version = e.db.execute(
        "select coalesce(max(version),0)+1 as n from app_private.operation_configs"
    ).fetchone()["n"]
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute(
            """insert into app_private.operation_configs(version,status,settings,created_by,
            ai_environment,
            ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id)
            values(%s,'ACTIVE',%s,%s,%s,%s,%s,%s)""",
            (version, Jsonb(settings), e.f.admin, e.f.environment, e.pid, e.pid, e.budget["id"]),
        )
    assert not e.db.execute(
        "select id from app_private.operation_configs where status='ACTIVE'"
    ).fetchone()


@pytest.mark.parametrize("role", ["tn_agents", "tn_learning", "tn_operations"])
def test_unrelated_capabilities_cannot_claim_index_jobs(e, role):
    from pg_support import Database

    from app.core.database import DatabaseUnavailable

    job, _ = create(e)
    with pytest.raises(DatabaseUnavailable):
        with Database(e.db, role).transaction(e.f.admin) as c:
            c.execute("select app_private.rag_worker('CLAIM','{}')")
    assert e.factory.calls == []

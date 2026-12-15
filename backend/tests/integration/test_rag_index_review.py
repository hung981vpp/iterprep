"""A4 review regressions: offline storage and disposable synthetic metadata only."""

import json
from types import SimpleNamespace
from uuid import uuid4

import psycopg
import pytest
from pg_support import Database
from test_provider_configuration import bridge as bridge
from test_provider_configuration import f as f
from test_rag_indexes import e as e
from test_rag_indexes import ready

from app.agents.provider_configuration.crypto import ControlError
from app.rag.indexes.contracts import BuildScope


def proof(e, source, target):
    a = e.db.execute("select app_private.rag_space(%s) as s", (source,)).fetchone()["s"]
    b = e.db.execute("select app_private.rag_space(%s) as s", (target,)).fetchone()["s"]
    now = e.db.execute("select extract(epoch from clock_timestamp())::bigint as n").fetchone()["n"]

    def epoch():
        return e.db.execute(
            "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
            (e.f.environment,),
        ).fetchone()["policy_epoch"]

    body = {
        "id": str(uuid4()),
        "environment": e.f.environment,
        "source_space_id": source,
        "source_sha256": a["sha256"],
        "target_space_id": target,
        "target_sha256": b["sha256"],
        "transformation": "IDENTITY",
        "valid_from": now - 100,
        "valid_until": now + 1000,
        "evidence_ref": "SYNTHETIC_IDENTITY_PROOF",
        "provenance": "SYNTHETIC_DISPOSABLE_ONLY",
    }
    row = e.operator.run("ATTEST_EQUIVALENCE", {"body": body}, epoch(), uuid4())
    e.service.accept_equivalence(e.f.admin, body["id"], row["sha256"])
    return row, body


def test_a_to_b_to_c_reuse_is_explicitly_unsupported_and_a_b_withdrawal_invalidates_b(e):
    from psycopg.types.json import Jsonb

    from app.rag.indexes.contracts import Acceptance

    a, a_row = ready(e)
    source = e.db.execute("select app_private.rag_space(%s) as s", (e.space,)).fetchone()["s"]
    b_space = "SYNTHETIC-B-" + uuid4().hex
    epoch = e.db.execute(
        "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
        (e.f.environment,),
    ).fetchone()["policy_epoch"]
    e.operator.run(
        "REGISTER_SPACE",
        {
            "id": b_space,
            "provider": "synthetic",
            "model": "SYNTHETIC-embedding",
            "contract": source["contract"],
        },
        epoch,
        uuid4(),
    )
    ab, _ = proof(e, e.space, b_space)
    bc, _ = proof(e, b_space, e.space)
    b_id, b_job = uuid4(), uuid4()
    target = e.db.execute("select app_private.rag_space(%s) as s", (b_space,)).fetchone()["s"]
    # Historical one-hop COPY fixture only. No provider promotion, no ACTIVE ai-v2,
    # no invented provider calls or LIVE_COMPATIBILITY result is created here.
    e.db.execute(
        """insert into
        app_private.rag_indexes(id,index_key,version,environment,embedding_space_id,space_sha256,dimensions,
        provider_id,check_id,manifest,corpus_sha256,sha256,build_sha256,content_sha256,evidence_class,expected_count,created_by)
        select
        %s,%s,1,environment,%s,%s,dimensions,provider_id,check_id,manifest,corpus_sha256,
        sha256,build_sha256,content_sha256,'SYNTHETIC_CONTRACT',expected_count,created_by from
        app_private.rag_indexes where id=%s""",
        (b_id, uuid4(), b_space, target["sha256"], a["index_id"]),
    )
    e.db.execute(
        """insert into
        app_private.ai_admin_jobs(id,kind,actor_id,environment,provider_id,credential_id,security_id,guard_security_id,
        budget_id,guard_budget_id,evidence_class,pins,request_hash,permit_id,reserved_units,unit_definition_id,status,deadline_at,finished_at,
        provider_calls,result_code,rag_index_id,build_request) select
        %s,kind,actor_id,environment,provider_id,credential_id,security_id,guard_security_id,budget_id,guard_budget_id,evidence_class,pins,
        request_hash,permit_id,0,unit_definition_id,'SUCCEEDED',deadline_at,clock_timestamp(),0,'build_ready',%s,%s
        from app_private.ai_admin_jobs where id=%s""",
        (
            b_job,
            b_id,
            Jsonb(
                {"reuse_index_id": a["index_id"], "equivalence_id": ab["id"], "new_source": False}
            ),
            a["id"],
        ),
    )
    e.db.execute(
        """insert into app_private.rag_index_sources select
        %s,source_version_id,source_checksum,chunk_manifest_sha256,expected_count from
        app_private.rag_index_sources where index_id=%s""",
        (b_id, a["index_id"]),
    )
    e.db.execute(
        """insert into
        app_private.rag_chunk_embeddings(index_id,chunk_id,text_hash,embedding,vector_sha256,producer_id,producer_check_id,
        produced_at,security_id,budget_id,call_id,origin_index_id,equivalence_id,copy_job_id)
        select
        %s,chunk_id,text_hash,embedding,vector_sha256,producer_id,producer_check_id,produced_at,security_id,budget_id,call_id,index_id,%s,%s
        from app_private.rag_chunk_embeddings where index_id=%s""",
        (b_id, ab["id"], b_job, a["index_id"]),
    )
    e.db.execute("update app_private.rag_indexes set state='READY' where id=%s", (b_id,))
    row = e.service.read(e.f.admin, "index", b_id)
    e.service.validate(
        e.f.admin,
        b_id,
        Acceptance(
            expected_sha256=row["sha256"],
            quality_evidence_ref="SYNTHETIC_ONLY",
            retrieval_policy_sha256="a" * 64,
        ),
    )
    assert e.service.read(e.f.admin, "index", b_id)["usable"]
    c = BuildScope.model_validate_json(
        json.dumps(
            e.scope.model_dump(mode="json")
            | {
                "reuse_index_id": str(b_id),
                "equivalence_id": bc["id"],
                "mode": "COPY_ONLY",
                "index_key": str(uuid4()),
            }
        )
    )
    with pytest.raises(ControlError, match="index_not_eligible"):
        e.service.preview(e.f.admin, c)
    epoch = e.db.execute(
        "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
        (e.f.environment,),
    ).fetchone()["policy_epoch"]
    e.operator.run("REVOKE_EQUIVALENCE", {"id": ab["id"]}, epoch, uuid4())
    assert not e.service.read(e.f.admin, "index", b_id)["usable"]
    assert e.service.read(e.f.admin, "index", a["index_id"])["usable"]
    with pytest.raises(ControlError):
        e.service.preview(e.f.admin, c)
    assert len(e.factory.calls) == 1
    assert (
        e.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s", (b_job,)
        ).fetchone()["n"]
        == 0
    )


@pytest.mark.parametrize("role", ["tn_operations", "tn_rag"])
@pytest.mark.parametrize("command", ["LIST", "PREVIEW", "CREATE", "GET"])
def test_expert_cannot_manage_general_corpus_direct_sql(e, role, command):
    e.db.execute(
        """insert into app_private.user_roles(user_id,role_code) values(%s,'expert') on conflict
        do nothing""",
        (e.f.admin,),
    )
    e.db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='admin'", (e.f.admin,)
    )
    from app.core.database import DatabaseUnavailable

    with pytest.raises(DatabaseUnavailable) as err:
        with Database(e.db, role).transaction(e.f.admin) as c:
            c.execute(
                "select app_private.rag_catalog(%s,%s)",
                (
                    command,
                    __import__("psycopg.types.json", fromlist=["Jsonb"]).Jsonb(
                        {"environment": e.f.environment, "limit": 10}
                    ),
                ),
            )
    assert err.value.__cause__.sqlstate == "42501"
    assert e.factory.calls == []


def test_admin_http_rejects_expert_before_parsing_or_mutation(e):
    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    e.db.execute(
        """insert into app_private.user_roles(user_id,role_code) values(%s,'expert') on conflict
        do nothing""",
        (e.f.admin,),
    )
    e.db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='admin'", (e.f.admin,)
    )
    app = create_app(Settings(_env_file=None))
    app.state.rag_index_service = e.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda _: Principal(e.f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as client:
        for method, path in [
            ("GET", "indexes"),
            ("POST", "reindexes/preview"),
            ("POST", "reindexes"),
            ("POST", "index-operation-drafts"),
        ]:
            response = client.request(
                method,
                "/v1/admin/ai/" + path,
                headers={"Authorization": "Bearer SYNTHETIC", "Idempotency-Key": str(uuid4())},
                **({"json": {}} if method == "POST" else {}),
            )
            assert response.status_code == 403 and "SYNTHETIC_SECRET" not in response.text
    assert e.factory.calls == []


def upload_case(e):
    from assessment_fixture import build_fixture

    from app.rag.indexes.contracts import IngestionBuild
    from app.rag.indexes.service import IndexService
    from app.rag.service import SourceInput

    framework = e.db.execute(
        "select id from app_private.frameworks where status='PUBLISHED' "
        "and technology='python' and level='FRESHER' order by id limit 1"
    ).fetchone()
    if framework:
        skills = e.db.execute(
            """select skill_id from app_private.framework_skills where framework_id=%s order by
        skill_id""",
            (framework["id"],),
        ).fetchall()
        base = SimpleNamespace(framework=framework["id"], skills=[r["skill_id"] for r in skills])
    else:
        base = build_fixture(
            e.db, lambda db: Database(db, "tn_assessment"), publication_fixture=True
        )
    e.db.execute(
        """insert into app_private.user_roles(user_id,role_code) values(%s,'expert') on conflict
        do nothing""",
        (e.f.admin,),
    )
    source = SourceInput(
        title="SYNTHETIC upload",
        origin_uri="https://example.invalid/synthetic",
        license_note="CC0 synthetic",
        usage_evidence="SYNTHETIC owned source",
        skill_ids=[str(base.skills[0])],
        framework_ids=[str(base.framework)],
        levels=["FRESHER"],
        technologies=["python"],
        content_type="text/markdown",
        text="SYNTHETIC owned knowledge " * 20,
        chunking={"version": "SYNTHETIC-v1", "size_chars": 200, "overlap_chars": 20},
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
    return IndexService(Database(e.db, "tn_rag"), e.f.environment), source, build


class ConditionalS3:
    def __init__(self, mode="normal", hook=None):
        self.objects = {}
        self.mode = mode
        self.hook = hook
        self.puts = 0
        self.gets = 0

    def put_object(self, **p):
        assert p["IfNoneMatch"] == "*"
        self.puts += 1
        if self.hook:
            self.hook()
        key = p["Key"]
        if self.mode == "failure":
            raise OSError("SYNTHETIC storage unavailable")
        if self.mode in ("identical", "conflict") and key not in self.objects:
            self.objects[key] = (
                p["Body"] if self.mode == "identical" else b"CONFLICT",
                p["ContentType"],
            )
        if key in self.objects:
            raise RuntimeError("SYNTHETIC PreconditionFailed")
        self.objects[key] = (p["Body"], p["ContentType"])

    def get_object(self, **p):
        from io import BytesIO

        self.gets += 1
        body, ct = self.objects[p["Key"]]
        return {"Body": BytesIO(body), "ContentType": ct}


def storage(client):
    from app.rag.storage import R2Storage

    return R2Storage(
        endpoint="https://synthetic.r2.cloudflarestorage.com",
        bucket="SYNTHETIC",
        access_key="SYNTHETIC",
        secret_key="SYNTHETIC",
        client=client,
    )


@pytest.mark.parametrize("mode", ["normal", "identical"])
def test_verified_conditional_upload_and_terminal_replay_have_no_extra_storage_calls(e, mode):
    svc, source, build = upload_case(e)
    client = ConditionalS3(mode)
    key = uuid4()
    result = svc.ingest(e.f.admin, source, build, key, storage(client))
    assert svc.ingestion_command(e.f.admin, "STATE", result["id"])["upload_verified"]
    from app.rag.indexes.worker import IndexWorker

    worker = IndexWorker(e.worker.service.db, e.resolver, e.f.environment, storage=storage(client))
    assert worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
    counts = (client.puts, client.gets, len(e.factory.calls))
    assert svc.ingest(e.f.admin, source, build, key, storage(client)) == result
    assert (client.puts, client.gets, len(e.factory.calls)) == counts


def test_conflicting_storage_bytes_fail_job_source_media_without_refunding_reservation(e):
    svc, source, build = upload_case(e)
    client = ConditionalS3("conflict")
    key = uuid4()
    with pytest.raises(ControlError, match="source_upload_conflict"):
        svc.ingest(e.f.admin, source, build, key, storage(client))
    row = e.db.execute(
        "select * from app_private.ai_admin_jobs where kind='REINDEX' and environment=%s",
        (e.f.environment,),
    ).fetchone()
    state = svc.ingestion_command(e.f.admin, "STATE", row["id"])
    assert (
        state["status"] == state["source_status"] == "FAILED"
        and state["media_status"] == "REJECTED"
    )
    assert row["upload_verified_at"] is None and row["reserved_units"] > 0
    assert e.worker.claim(e.f.admin) is None and e.factory.calls == []
    before = (client.puts, client.gets)
    svc.ingest(e.f.admin, source, build, key, storage(client))
    assert (client.puts, client.gets) == before


def test_upload_failure_blocks_claim_and_can_retry_same_receipt_with_conditional_storage(e):
    svc, source, build = upload_case(e)
    client = ConditionalS3("failure")
    key = uuid4()
    with pytest.raises(ControlError, match="source_upload_unavailable"):
        svc.ingest(e.f.admin, source, build, key, storage(client))
    row = e.db.execute(
        "select * from app_private.ai_admin_jobs where kind='REINDEX' and environment=%s",
        (e.f.environment,),
    ).fetchone()
    assert row["status"] == "QUEUED" and row["upload_verified_at"] is None
    assert e.worker.claim(e.f.admin) is None and e.f.admin not in e.worker.owners()
    assert e.worker.maintain() == 0 and e.factory.calls == []
    client.mode = "normal"
    result = svc.ingest(e.f.admin, source, build, key, storage(client))
    assert (
        result["id"] == str(row["id"])
        and svc.ingestion_command(e.f.admin, "STATE", row["id"])["upload_verified"]
    )


def test_storage_io_has_no_transaction_and_pending_job_cannot_be_claimed_or_read(e):
    svc, source, build = upload_case(e)
    observed = []

    def during_upload():
        assert e.db.execute("select current_setting('role') as r").fetchone()["r"] == "none"
        assert e.worker.claim(e.f.admin) is None
        assert e.f.admin not in e.worker.owners()
        row = e.db.execute(
            "select id from app_private.ai_admin_jobs where kind='REINDEX' and environment=%s",
            (e.f.environment,),
        ).fetchone()
        with pytest.raises(ControlError, match="stale_index_lease"):
            with e.worker.service.transaction(e.f.admin) as c:
                e.worker.command(
                    c,
                    "READ_BATCH",
                    {"id": str(row["id"]), "lease_token": str(uuid4()), "ordinal": 0},
                )
        observed.append(True)

    result = svc.ingest(
        e.f.admin, source, build, uuid4(), storage(ConditionalS3(hook=during_upload))
    )
    assert observed and e.worker.claim(e.f.admin)["id"] == result["id"] and e.factory.calls == []


@pytest.mark.parametrize("cause", ["locked_owner", "failed_source"])
def test_pending_upload_cleanup_is_consistent_and_reservation_stays_charged(e, cause):
    svc, source, build = upload_case(e)
    with pytest.raises(ControlError):
        svc.ingest(e.f.admin, source, build, uuid4(), storage(ConditionalS3("failure")))
    row = e.db.execute(
        "select * from app_private.ai_admin_jobs where kind='REINDEX' and environment=%s",
        (e.f.environment,),
    ).fetchone()
    sid = row["build_request"]["source_ids"][0]
    if cause == "locked_owner":
        e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.f.admin,))
    else:
        e.db.execute("update app_private.source_versions set status='FAILED' where id=%s", (sid,))
    assert e.worker.maintain() == 1
    row = e.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (row["id"],)
    ).fetchone()
    assert row["status"] == "FAILED" and row["reserved_units"] > 0
    assert e.db.execute(
        "select status from app_private.source_versions where id=%s", (sid,)
    ).fetchone()["status"] == ("FAILED" if cause == "locked_owner" else "FAILED")
    assert (
        e.db.execute(
            """select m.status from app_private.media_objects m join app_private.source_versions s
        on m.id=(s.processing_meta->>'private_media_id')::uuid where s.id=%s""",
            (sid,),
        ).fetchone()["status"]
        == "REJECTED"
    )
    assert e.factory.calls == []


def test_managed_source_activation_http_needs_no_legacy_provider_key(e):
    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app
    from app.rag.indexes.worker import IndexWorker
    from app.rag.service import RAGService

    svc, source, build = upload_case(e)
    client = ConditionalS3()
    st = storage(client)
    result = svc.ingest(e.f.admin, source, build, uuid4(), st)
    worker = IndexWorker(e.worker.service.db, e.resolver, e.f.environment, storage=st)
    assert worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
    app = create_app(Settings(_env_file=None))
    assert app.state.rag_service is None
    app.state.rag_source_activation = RAGService(Database(e.db, "tn_rag"), None, None)
    app.state.token_verifier = SimpleNamespace(
        verify=lambda _: Principal(e.f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as client:
        r = client.post(
            "/v1/knowledge/sources/" + result["source_id"] + "/activate",
            headers={"Authorization": "Bearer SYNTHETIC"},
        )
        assert r.status_code == 200 and r.json()["status"] == "ACTIVE"


@pytest.mark.parametrize(
    "withdrawal", ["retire", "revoke_credential", "revoke_provider", "revoke_security"]
)
def test_historical_provider_validity_distinguishes_auth_retirement_from_integrity(e, withdrawal):
    if withdrawal == "retire":
        e.db.execute(
            "update app_private.ai_provider_versions set state='RETIRED' where id=%s", (e.pid,)
        )
    elif withdrawal == "revoke_provider":
        e.db.execute(
            "update app_private.ai_provider_versions set state='REVOKED' where id=%s", (e.pid,)
        )
    elif withdrawal == "revoke_credential":
        e.db.execute(
            """update app_private.ai_provider_credentials set state='REVOKED' where id=(select
        credential_id from app_private.ai_provider_versions where id=%s)""",
            (e.pid,),
        )
    else:
        e.db.execute(
            """update app_private.ai_security_policies set state='REVOKED' where id=(select
        security_id from app_private.ai_provider_versions where id=%s)""",
            (e.pid,),
        )
    if withdrawal == "retire":
        assert (
            e.db.execute(
                "select app_private.rag_provider_history(%s,%s) as p", (e.pid, e.qid)
            ).fetchone()["p"]["state"]
            == "RETIRED"
        )
    else:
        with pytest.raises(psycopg.errors.CheckViolation):
            e.db.execute("select app_private.rag_provider_history(%s,%s)", (e.pid, e.qid))
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute("select app_private.rag_provider(%s,%s)", (e.pid, e.qid))


def test_legacy_missing_provider_is_not_admitted_just_because_resolver_exists(monkeypatch):
    from ai_fixture import request, setup_ai
    from pg_support import Bridge

    from app.agents.provider_configuration.crypto import Keyrings
    from app.agents.provider_configuration.policies import PolicyTrust
    from app.agents.provider_runtime.resolver import ProviderResolver
    from app.agents.service import AIError

    db = Bridge()
    try:
        legacy = setup_ai(db, lambda d, role="tn_assessment": Database(d, role))
        legacy.ai.provider = None
        legacy.ai.resolver = ProviderResolver(Keyrings(""), PolicyTrust("", "unconfigured"))

        def no_context(*args):
            raise AssertionError("Missing-provider admission must fail first")

        monkeypatch.setattr("app.agents.service.build_job_context", no_context)
        with pytest.raises(AIError, match="ai_provider_unavailable"):
            legacy.ai.create(legacy.user, request(legacy), uuid4())
        assert db.execute("select count(*) as n from app_private.ai_runs").fetchone()["n"] == 0
    finally:
        db.close()


def test_expired_equivalence_is_not_accepted_as_current_lineage_proof(e):
    # A malformed/historical proof is inserted ONLY into the disposable test DB to
    # exercise rejection, never to fabricate live provider evidence or activation.
    from psycopg.types.json import Jsonb

    source = e.db.execute("select app_private.rag_space(%s) as s", (e.space,)).fetchone()["s"]
    target = "SYNTHETIC-expired-" + uuid4().hex
    epoch = e.db.execute(
        "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
        (e.f.environment,),
    ).fetchone()["policy_epoch"]
    e.operator.run(
        "REGISTER_SPACE",
        {
            "id": target,
            "provider": "SYNTHETIC",
            "model": "SYNTHETIC-embedding",
            "contract": source["contract"],
        },
        epoch,
        uuid4(),
    )
    other = e.db.execute("select app_private.rag_space(%s) as s", (target,)).fetchone()["s"]
    now = e.db.execute("select extract(epoch from clock_timestamp())::bigint as n").fetchone()["n"]
    body = {
        "id": str(uuid4()),
        "environment": e.f.environment,
        "source_space_id": e.space,
        "target_space_id": target,
        "source_sha256": source["sha256"],
        "target_sha256": other["sha256"],
        "transformation": "IDENTITY",
        "valid_from": now - 100,
        "valid_until": now - 1,
        "evidence_ref": "SYNTHETIC_EXPIRED",
        "provenance": "SYNTHETIC_REJECTION_FIXTURE",
    }
    e.db.execute(
        """insert into
        app_private.embedding_space_equivalences(id,environment,source_space_id,target_space_id,source_sha256,target_sha256,
        body,sha256,state,operator_ref,accepted_by,accepted_at)
        values(%s,%s,%s,%s,%s,%s,%s,app_private.rag_sha(%s),'ACCEPTED',%s,%s,clock_timestamp())""",
        (
            body["id"],
            e.f.environment,
            e.space,
            target,
            source["sha256"],
            other["sha256"],
            Jsonb(body),
            Jsonb(body),
            uuid4(),
            e.f.admin,
        ),
    )
    assert not e.db.execute(
        "select app_private.rag_equivalent(%s,%s,%s,%s) as ok",
        (e.space, target, body["id"], e.f.environment),
    ).fetchone()["ok"]


@pytest.mark.parametrize("command", ["STATE", "VERIFY_UPLOAD", "UPLOAD_CONFLICT"])
def test_expert_cannot_access_another_experts_pending_upload_direct_sql(e, command):
    from psycopg.types.json import Jsonb

    from app.core.database import DatabaseUnavailable

    svc, source, build = upload_case(e)
    with pytest.raises(ControlError, match="source_upload_unavailable"):
        svc.ingest(e.f.admin, source, build, uuid4(), storage(ConditionalS3("failure")))
    job = e.db.execute(
        "select id from app_private.ai_admin_jobs where kind='REINDEX' and environment=%s",
        (e.f.environment,),
    ).fetchone()["id"]
    stranger = uuid4()
    e.db.execute(
        "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
        (stranger, Jsonb({"name": "SYNTHETIC expert"})),
    )
    e.db.execute(
        "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')",
        (stranger,),
    )
    with pytest.raises(DatabaseUnavailable) as error:
        with svc.db.transaction(stranger) as c:
            c.execute(
                "select app_private.rag_ingestion(%s,%s)",
                (command, Jsonb({"id": str(job), "environment": e.f.environment})),
            )
    assert error.value.__cause__.sqlstate == "42501"
    assert not svc.ingestion_command(e.f.admin, "STATE", job)["upload_verified"]
    sid = svc.ingestion_command(e.f.admin, "STATE", job)["source_id"]
    with svc.db.transaction(stranger) as c:
        assert (
            c.execute("select id from app_private.source_versions where id=%s", (sid,)).fetchone()
            is None
        )
        assert (
            c.execute(
                "update app_private.source_versions set status='FAILED' where id=%s returning id",
                (sid,),
            ).fetchone()
            is None
        )
    assert e.worker.claim(e.f.admin) is None and e.factory.calls == []


def test_failure_after_verified_upload_cleans_unbound_media_and_preserves_reservation(e):
    from app.agents.provider import ProviderError
    from app.rag.indexes.worker import IndexWorker

    svc, source, build = upload_case(e)
    st = storage(ConditionalS3())
    job = svc.ingest(e.f.admin, source, build, uuid4(), st)
    assert (
        e.db.execute(
            "select media_object_id from app_private.source_versions where id=%s",
            (job["source_id"],),
        ).fetchone()["media_object_id"]
        is None
    )
    e.factory.error = ProviderError("provider_timeout")
    worker = IndexWorker(e.worker.service.db, e.resolver, e.f.environment, storage=st)
    assert worker.work_once(e.f.admin)["status"] == "FAILED"
    state = svc.ingestion_command(e.f.admin, "STATE", job["id"])
    assert state["source_status"] == "FAILED" and state["media_status"] == "REJECTED"
    row = e.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (job["id"],)
    ).fetchone()
    assert row["status"] == "FAILED" and row["reserved_units"] > 0 and row["provider_calls"] == 1
    assert len(e.factory.calls) == 1


def test_historical_config_unavailability_keeps_read_transaction_usable(e):
    from psycopg.types.json import Jsonb

    with Database(e.db, "tn_agents").transaction(e.f.admin, read_only=True) as c:
        result = c.execute(
            "select app_private.rag_ai('HISTORY_CONFIG',%s) as result",
            (Jsonb({"id": str(uuid4())}),),
        ).fetchone()["result"]
        assert result == {"unavailable": True}
        assert c.execute("select 1 as ok").fetchone()["ok"] == 1
    assert e.factory.calls == []


@pytest.mark.parametrize("role", ["tn_agents", "tn_learning"])
def test_historical_reader_is_role_bound_read_only_and_keeps_transaction_usable(e, role):
    from app.agents.service import AIError, AIService

    # No ACTIVE ai-v2 is invented; exercise the real guarded unavailable path.
    with Database(e.db, role).transaction(e.f.admin, read_only=True) as c:
        assert c.execute("show transaction_read_only").fetchone()["transaction_read_only"] == "on"
        result = c.execute(
            "select app_private.rag_history_config(%s) as result", (uuid4(),)
        ).fetchone()["result"]
        assert result == {"unavailable": True}
        with pytest.raises(AIError, match="managed_provenance_unavailable"):
            AIService.managed_scope(c, uuid4(), historical=True)
        assert c.execute("select 1 as ok").fetchone()["ok"] == 1
    assert e.factory.calls == []

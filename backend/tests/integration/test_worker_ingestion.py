"""SYNTHETIC isolated maintenance and pre-external-ingestion quota regressions."""

import time
from uuid import UUID, uuid4

import pytest
from ai_fixture import request, setup_ai, source
from pg_support import Bridge, Database
from psycopg.types.json import Jsonb

from app.agents.worker import Scheduler
from app.core.database import DatabaseUnavailable


@pytest.fixture
def env():
    db = Bridge()
    try:
        yield setup_ai(db, lambda d, role="tn_assessment": Database(d, role))
    finally:
        db.close()


def replace_ingestion_policy(e, **changes):
    cfg = e.db.execute(
        "select * from app_private.operation_configs where id=%s", (e.operation_config,)
    ).fetchone()
    settings = cfg["settings"]
    settings["source_ingestion"].update(changes)
    e.db.execute(
        "update app_private.operation_configs set status='RETIRED' where id=%s", (cfg["id"],)
    )
    new = e.db.execute(
        "insert into app_private.operation_configs(version,settings,created_by) values(%s,"
        "%s,%s) returning id",
        (cfg["version"] + 1, Jsonb(settings), e.expert),
    ).fetchone()["id"]
    e.db.execute("update app_private.operation_configs set status='ACTIVE' where id=%s", (new,))
    return new


@pytest.mark.parametrize("revoke", ["locked", "role", "config", "goal"])
def test_maintenance_cleans_revoked_owners_without_context_access(env, revoke):
    e = env
    job = e.ai.create(e.user, request(e), uuid4())
    e.ai.claim(e.user)
    if revoke == "locked":
        e.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (e.user,))
    elif revoke == "role":
        e.db.execute(
            "delete from app_private.user_roles where user_id=%s and role_code='learner'", (e.user,)
        )
    elif revoke == "config":
        e.db.execute(
            "update app_private.operation_configs set status='RETIRED' where id=%s",
            (e.operation_config,),
        )
    else:
        e.db.execute("update app_private.learner_goals set is_current=false where id=%s", (e.goal,))
    maintenance = Database(e.db, "tn_ai_maintenance")
    with maintenance.transaction(UUID(int=0)) as c:
        assert c.execute("select app_private.maintain_ai_jobs(10) as n").fetchone()["n"] == 1
        assert c.execute("select * from app_private.ai_worker_owners(10)").fetchall() == []
    row = e.db.execute(
        "select status,usage_data from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()
    assert row["status"] == "FAILED" and row["usage_data"]["prior_claim_usage_unknown"] is True
    assert e.provider.calls == []
    for table in ("ai_runs", "question_versions", "skill_results"):
        with pytest.raises(DatabaseUnavailable):
            with maintenance.transaction(UUID(int=0)) as c:
                c.execute("select * from app_private." + table)


def test_expired_job_releases_concurrent_reservation_but_not_window_charge():
    db = Bridge()
    try:
        e = setup_ai(
            db,
            lambda d, role="tn_assessment": Database(d, role),
            deadline_seconds=1,
            lease_seconds=1,
        )
        job = e.ai.create(e.user, request(e), uuid4())
        time.sleep(1.05)
        with Database(db, "tn_ai_maintenance").transaction(UUID(int=0)) as c:
            assert c.execute("select app_private.maintain_ai_jobs(10) as n").fetchone()["n"] == 1
        row = db.execute(
            "select status,error_code,reserved_budget from app_private.ai_runs where id=%s",
            (job.id,),
        ).fetchone()
        assert (
            row["status"] == "FAILED"
            and row["error_code"] == "job_expired"
            and float(row["reserved_budget"]) > 0
        )
        assert (
            db.scalar(
                "select count(*) as id from app_private.ai_runs where status in ('QUEUED',"
                "'RUNNING')"
            )
            == 0
        )
        assert e.provider.calls == []
    finally:
        db.close()


def test_scheduler_idle_batch_is_bounded_and_has_no_provider_calls(env):
    e = env
    scheduler = Scheduler(Database(e.db, "tn_ai_maintenance"), e.ai, batch_size=2, concurrency=1)
    assert scheduler.tick() == {"cleaned": 0, "outcomes": []}
    assert e.provider.calls == []


def test_ingestion_quota_blocks_before_storage_or_embedding_and_replay_is_free(env, monkeypatch):
    e = env
    replace_ingestion_policy(e, owner_window_units=1.0)
    calls = []
    put = e.storage.put

    def record(*args):
        calls.append(1)
        return put(*args)

    monkeypatch.setattr(e.storage, "put", record)
    result, body, key = source(e)
    before = list(e.provider.calls)
    assert e.rag.ingest(e.expert, body, key) == result | {"status": "ACTIVE"}
    with pytest.raises(DatabaseUnavailable) as err:
        source(e)
    assert "quota" in str(err.value.__cause__).lower()
    assert len(calls) == 1 and e.provider.calls == before
    assert e.db.scalar("select count(*) as id from app_private.source_ingestion_reservations") == 1


def test_failed_ingestion_attempt_remains_charged_and_retry_has_new_ledger_row(env, monkeypatch):
    e = env
    original = e.provider.embed

    def bad(*args, **kwargs):
        raise ValueError("SYNTHETIC failed paid request")

    monkeypatch.setattr(e.provider, "embed", bad)
    # Keep the same request identity on retry, rather than creating a fresh source.
    from app.rag.pipeline import ChunkPolicy
    from app.rag.service import SourceInput

    body = SourceInput(
        title="SYNTHETIC",
        origin_uri=None,
        license_note="CC0",
        usage_evidence="Authored fixture",
        skill_ids=[str(e.skills[0])],
        framework_ids=[str(e.framework)],
        levels=["FRESHER"],
        technologies=["python"],
        content_type="text/plain",
        text="SYNTHETIC owned content.",
        chunking=ChunkPolicy(version="SYNTHETIC-v1", size_chars=250, overlap_chars=0),
    )
    key = uuid4()
    with pytest.raises(ValueError):
        e.rag.ingest(e.expert, body, key)
    monkeypatch.setattr(e.provider, "embed", original)
    assert e.rag.ingest(e.expert, body, key)["status"] == "READY"
    rows = e.db.execute(
        "select status,usage_data from app_private.source_ingestion_reservations order by "
        "created_at"
    ).fetchall()
    assert [r["status"] for r in rows] == ["FAILED", "SUCCEEDED"]
    assert rows[0]["usage_data"]["unknown_provider_usage"] is True


def test_crashed_ingestion_reservation_expires_and_retry_stays_charged(env, monkeypatch):
    from app.agents.worker import SYSTEM_ACTOR

    e = env
    replace_ingestion_policy(e, lease_seconds=1)
    original = e.provider.embed

    def crash(*args, **kwargs):
        raise SystemExit("SYNTHETIC worker process loss")

    monkeypatch.setattr(e.provider, "embed", crash)
    from app.rag.pipeline import ChunkPolicy
    from app.rag.service import SourceInput

    body = SourceInput(
        title="SYNTHETIC crash",
        origin_uri=None,
        license_note="CC0",
        usage_evidence="Authored fixture",
        skill_ids=[str(e.skills[0])],
        framework_ids=[str(e.framework)],
        levels=["FRESHER"],
        technologies=["python"],
        content_type="text/plain",
        text="SYNTHETIC owned content.",
        chunking=ChunkPolicy(version="SYNTHETIC-v1", size_chars=250, overlap_chars=0),
    )
    key = uuid4()
    with pytest.raises(SystemExit):
        e.rag.ingest(e.expert, body, key)
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.source_ingestion_reservations where "
            "status='RUNNING'"
        )
        == 1
    )
    time.sleep(1.05)
    with Database(e.db, "tn_ai_maintenance").transaction(SYSTEM_ACTOR) as c:
        assert c.execute("select app_private.maintain_ingestion(10) as n").fetchone()["n"] == 1
    monkeypatch.setattr(e.provider, "embed", original)
    assert e.rag.ingest(e.expert, body, key)["status"] == "READY"
    rows = e.db.execute(
        "select status,usage_data from app_private.source_ingestion_reservations order "
        "by created_at"
    ).fetchall()
    assert [r["status"] for r in rows] == ["EXPIRED", "SUCCEEDED"]
    assert rows[0]["usage_data"]["unknown_after_crash_or_owner_revocation"] is True


@pytest.mark.parametrize("revocation", ["config", "owner"])
def test_ingestion_rechecks_before_embedding_and_never_calls_invalid_provider(
    env, monkeypatch, revocation
):
    from app.rag.service import RAGError

    e = env
    original = e.storage.get

    def invalidate(*args):
        raw = original(*args)
        if revocation == "config":
            e.db.execute(
                "update app_private.operation_configs set status='RETIRED' where id=%s",
                (e.operation_config,),
            )
        else:
            e.db.execute(
                "update public.profiles set account_status='LOCKED' where id=%s", (e.expert,)
            )
        return raw

    monkeypatch.setattr(e.storage, "get", invalidate)
    # A revoked expert cannot perform owner-scoped failure cleanup; maintenance does that.
    expected = (RAGError, DatabaseUnavailable) if revocation == "owner" else RAGError
    with pytest.raises(expected):
        source(e)
    assert e.provider.calls == []
    with Database(e.db, "tn_ai_maintenance").transaction(UUID(int=0)) as c:
        c.execute("select app_private.maintain_ingestion(10)")
    row = e.db.execute("select status from app_private.source_ingestion_reservations").fetchone()
    assert row["status"] in ("FAILED", "EXPIRED")
    assert e.db.scalar("select count(*) as id from app_private.source_chunks") == 0

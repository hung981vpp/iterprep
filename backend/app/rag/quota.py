"""Versioned ingestion envelope; every retry remains charged in its own ledger row."""

from contextlib import contextmanager
from datetime import timedelta
from typing import Literal
from uuid import uuid4

from psycopg.types.json import Jsonb
from pydantic import Field, model_validator

from app.agents.contracts import Strict
from app.assessment.repository import timestamp


class IngestionPolicy(Strict):
    version: Literal["ingestion-v1"]
    purpose: Literal["TEST", "OPERATIONAL"]
    accepted: bool
    evidence_ref: str = Field(min_length=1)
    max_bytes: int = Field(ge=1, le=2000000)
    max_chunks: int = Field(ge=1, le=128)
    window_seconds: int = Field(ge=60, le=2592000)
    reservation_units: float = Field(gt=0)
    owner_window_units: float = Field(gt=0)
    global_window_units: float = Field(gt=0)
    owner_concurrency: int = Field(ge=1, le=100)
    global_concurrency: int = Field(ge=1, le=1000)
    max_attempts: int = Field(ge=1, le=10)
    lease_seconds: int = Field(ge=1, le=300)

    @model_validator(mode="after")
    def accepted_policy(self):
        if not self.accepted or not self.evidence_ref.strip():
            raise ValueError("Unaccepted ingestion policy")
        return self


def reserve(c, user, sid, mid, body, allow_test):
    from app.rag.pipeline import chunk_text
    from app.rag.service import RAGError

    c.execute("select pg_advisory_xact_lock_shared(247,9)")
    c.execute("select pg_advisory_xact_lock(247,8)")
    c.execute("select pg_advisory_xact_lock(hashtextextended(%s,81))", (sid,))
    # Cleanup also locks quota before ledger rows; never invert that order on retry.
    c.execute("select pg_advisory_xact_lock(247,10)")
    cfg = c.execute(
        "select id,version,settings from app_private.operation_configs where status='ACTIVE'"
    ).fetchone()
    try:
        policy = IngestionPolicy.model_validate(cfg["settings"]["source_ingestion"])
    except (ValueError, KeyError, TypeError):
        raise RAGError("ingestion_policy_missing_or_invalid") from None
    if policy.purpose == "TEST" and not allow_test:
        raise RAGError("test_configuration")
    old = c.execute(
        "select * from app_private.source_ingestion_reservations where source_id=%s and "
        "status='RUNNING'",
        (sid,),
    ).fetchone()
    now = timestamp(c.execute("select clock_timestamp() as now").fetchone()["now"])
    if old:
        if timestamp(old["lease_until"]) > now:
            raise RAGError("source_processing")
        c.execute(
            "update app_private.source_ingestion_reservations set status='EXPIRED',"
            "finished_at=clock_timestamp(),usage_data=%s where id=%s",
            (Jsonb({"unknown_after_crash": True}), old["id"]),
        )
    return c.execute(
        """insert into app_private.source_ingestion_reservations
        (id,source_id,media_id,owner_id,config_id,policy,reserved_units,byte_size,chunk_count,lease_until)
        values(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) returning *""",
        (
            uuid4(),
            sid,
            mid,
            user,
            cfg["id"],
            Jsonb(policy.model_dump(mode="json")),
            policy.reservation_units,
            len(body.text.encode()),
            len(chunk_text(body.text.encode(), sid, body.chunking, body.content_type)),
            now + timedelta(seconds=policy.lease_seconds),
        ),
    ).fetchone()


def check(c, reservation):
    from app.rag.service import RAGError

    c.execute("select pg_advisory_xact_lock_shared(247,9)")
    c.execute("select pg_advisory_xact_lock(247,8)")
    cfg = c.execute(
        "select settings from app_private.operation_configs where id=%s and status='ACTIVE'",
        (reservation["config_id"],),
    ).fetchone()
    row = c.execute(
        "select * from app_private.source_ingestion_reservations where id=%s for update",
        (reservation["id"],),
    ).fetchone()
    now = timestamp(c.execute("select clock_timestamp() as now").fetchone()["now"])
    if not row or row["status"] != "RUNNING" or timestamp(row["lease_until"]) <= now:
        raise RAGError("stale_source_lease")
    if not cfg or cfg["settings"].get("source_ingestion") != reservation["policy"]:
        raise RAGError("ingestion_policy_revoked")


def finish(c, reservation, usage):
    check(c, reservation)
    c.execute(
        "update app_private.source_ingestion_reservations set status='SUCCEEDED',"
        "finished_at=clock_timestamp(),usage_data=%s where id=%s",
        (Jsonb(usage | {"actual_cost_known": False}), reservation["id"]),
    )


@contextmanager
def attempt(database, user, reservation):
    try:
        yield
    except Exception:
        with database.transaction(user) as c:
            c.execute("select pg_advisory_xact_lock_shared(247,9)")
            c.execute("select pg_advisory_xact_lock(247,8)")
            c.execute(
                "update app_private.source_ingestion_reservations set status='FAILED',"
                "finished_at=clock_timestamp(),usage_data=%s where id=%s and "
                "status='RUNNING'",
                (
                    Jsonb({"unknown_provider_usage": True, "actual_cost_known": False}),
                    reservation["id"],
                ),
            )
            c.execute(
                "update app_private.source_versions set status='FAILED' where id=%s and "
                "status='PROCESSING' and processing_meta->>'token'=%s",
                (reservation["source_id"], str(reservation["id"])),
            )
        raise

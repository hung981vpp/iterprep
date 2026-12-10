"""Native multi-connection tests; opt in only against an explicitly disposable loopback DB."""

import os
import threading
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import urlsplit
from uuid import uuid4

import psycopg
import pytest
from assessment_fixture import build_fixture
from psycopg.rows import dict_row

from app.assessment.repository import AssessmentError
from app.core.database import _check_module_connection

ROOT = Path(__file__).resolve().parents[3]
DSN = os.environ.get("ITERPREP_NATIVE_TEST_DSN", "")
pytestmark = pytest.mark.skipif(
    not DSN,
    reason="Native disposable PostgreSQL not configured; PGlite does not verify concurrency",
)


class NativeBridge:
    def __init__(self, dsn):
        self.dsn = dsn
        self.connection = psycopg.connect(dsn, autocommit=True, row_factory=dict_row)

    def execute(self, sql, params=()):
        return self.connection.execute(sql, params if params else None, prepare=False)

    def scalar(self, sql, params=()):
        return self.execute(sql, params).fetchone()["id"]

    def close(self):
        self.connection.close()


class NativeCapability:
    def __init__(self, bridge):
        self.dsn = bridge.dsn
        self.pids = set()
        self.lock = threading.Lock()
        self.race_gate = None
        self.race_pids = []

    @contextmanager
    def transaction(self, user):
        with psycopg.connect(
            self.dsn, user="tn_assessment_api", autocommit=True, row_factory=dict_row
        ) as c:
            _check_module_connection(c, "tn_assessment_api", "tn_assessment")
            with self.lock:
                self.pids.add(c.info.backend_pid)
                if self.race_gate is not None:
                    self.race_pids.append(c.info.backend_pid)
            if self.race_gate is not None:
                # Both real connections are alive before either transaction competes for locks.
                self.race_gate.wait(timeout=10)
            with c.transaction():
                c.execute("set local role tn_assessment")
                c.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(user),))
                c.execute("set local statement_timeout='5s'")
                yield c


@pytest.fixture(scope="module")
def native():
    target = urlsplit(DSN)
    if os.environ.get("ITERPREP_NATIVE_DISPOSABLE") != "1" or target.hostname not in (
        "localhost",
        "127.0.0.1",
        "::1",
    ):
        pytest.fail("Refuse native tests without disposable loopback opt-in")
    db = NativeBridge(DSN)
    try:
        # Dedicated ephemeral CI service; never target hosted/project DBs.
        db.execute(
            "create role anon; create role authenticated; "
            "create role service_role bypassrls; "
            "create schema auth; "
            "create table auth.users(id uuid primary key,raw_user_meta_data jsonb); "
            "create function auth.uid() returns uuid language sql stable as "
            "$$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$; "
            "grant usage on schema auth to anon,authenticated"
        )
        for p in sorted((ROOT / "supabase/migrations").glob("*.sql")):
            db.execute(p.read_text(encoding="utf-8"))
        db.execute(
            """revoke usage on schema auth from tn_identity,tn_content,tn_assessment,
        tn_learning,tn_agents,tn_rag,tn_operations"""
        )
        # Only this disposable test server uses trust auth; no runtime credentials are committed.
        db.execute("alter role tn_assessment_api login")
        yield build_fixture(db, NativeCapability)
    finally:
        db.close()


def race(function_a, function_b, capability):
    capability.race_gate = threading.Barrier(2)
    gate = threading.Barrier(2)

    def run(function):
        gate.wait(timeout=10)
        try:
            return function()
        except AssessmentError as error:
            return error.code

    try:
        with ThreadPoolExecutor(max_workers=2) as pool:
            a = pool.submit(run, function_a)
            b = pool.submit(run, function_b)
            values = a.result(timeout=20), b.result(timeout=20)
            assert len(set(capability.race_pids[-2:])) == 2
            return values
    finally:
        capability.race_gate = None


def test_two_connections_same_key_replay_once(native):
    s = native.service
    session = s.start(native.user, native.goal, uuid4())
    key = uuid4()

    def fn():
        return s.answer(native.user, session.id, session.current_item.item_id, "A", key)

    a, b = race(fn, fn, native.repository.database)
    assert a == b and a.answered_count == 1
    assert len(native.repository.database.pids) >= 2
    assert (
        native.db.scalar(
            "select count(*) as id from app_private.assessment_items "
            "where assessment_id=%s and state='ANSWERED'",
            (session.id,),
        )
        == 1
    )
    assert (
        native.db.scalar(
            "select count(*) as id from app_private.request_receipts "
            "where operation='assessment.answer' and idempotency_key=%s",
            (key,),
        )
        == 1
    )
    s.transition(native.user, session.id, "cancel", uuid4())


def test_two_keys_answering_same_item_cannot_double_update(native):
    s = native.service
    session = s.start(native.user, native.goal, uuid4())
    a, b = race(
        lambda: s.answer(native.user, session.id, session.current_item.item_id, "A", uuid4()),
        lambda: s.answer(native.user, session.id, session.current_item.item_id, "B", uuid4()),
        native.repository.database,
    )
    assert sum(not isinstance(x, str) for x in (a, b)) == 1
    assert "item_not_current" in (a, b)
    assert s.get(native.user, session.id).answered_count == 1
    s.transition(native.user, session.id, "cancel", uuid4())


def test_native_rls_blocks_other_owner_and_direct_client_read(native):
    with native.repository.transaction(native.other) as c:
        assert c.execute("select * from app_private.assessments").fetchall() == []
    native.db.execute("set role authenticated")
    try:
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            native.db.execute("select * from app_private.assessment_items")
    finally:
        native.db.execute("reset role")


def test_same_key_different_bodies_conflict_under_real_concurrency(native):
    s = native.service
    session = s.start(native.user, native.goal, uuid4())
    key = uuid4()
    a, b = race(
        lambda: s.answer(native.user, session.id, session.current_item.item_id, "A", key),
        lambda: s.answer(native.user, session.id, session.current_item.item_id, "B", key),
        native.repository.database,
    )
    assert sum(not isinstance(value, str) for value in (a, b)) == 1
    assert "idempotency_conflict" in (a, b)
    assert s.get(native.user, session.id).answered_count == 1
    s.transition(native.user, session.id, "cancel", uuid4())

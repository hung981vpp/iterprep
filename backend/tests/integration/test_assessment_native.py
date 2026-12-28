"""Native multi-connection tests; opt in only against an explicitly disposable loopback DB."""

import os
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import urlsplit
from uuid import uuid4

import psycopg
import pytest
from assessment_fixture import add_synthetic_questions, build_fixture
from diagnosis_fixture import install_diagnosis, knowledge_rows
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from app.assessment.repository import AssessmentError
from app.core.database import DatabaseUnavailable, ModuleDatabase, _check_module_connection
from app.questions.repository import QuestionRepository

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


class NativeCapability(ModuleDatabase):
    """Use the production transaction implementation against explicit disposable CI PostgreSQL."""

    def __init__(self, bridge, *, role="tn_assessment"):
        self.dsn = bridge.dsn
        self.role = role
        self.pool = ConnectionPool(
            self.dsn,
            min_size=0,
            max_size=8,
            open=True,
            kwargs={"user": f"{role}_api", "autocommit": True, "row_factory": dict_row},
            configure=lambda c: _check_module_connection(c, f"{role}_api", role),
        )
        self.pids = set()
        self.lock = threading.Lock()
        self.race_gate = None
        self.race_pids = []

    @contextmanager
    def transaction(self, user, *, read_only=False):
        with super().transaction(user, read_only=read_only) as c:
            with self.lock:
                self.pids.add(c.info.backend_pid)
                if self.race_gate is not None:
                    self.race_pids.append(c.info.backend_pid)
            if self.race_gate is not None:
                self.race_gate.wait(timeout=10)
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
        db.execute("alter role tn_assessment_api login; alter role tn_content_api login")
        env = build_fixture(db, NativeCapability, publication_fixture=True)
        try:
            yield env
        finally:
            env.repository.database.close()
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


def test_mobile_login_native_replay_has_one_server_timestamp(native):
    from app.identity.repository import PostgresAccountRepository

    db = native.db
    user, session = uuid4(), uuid4()
    db.execute("insert into auth.users(id,raw_user_meta_data) values(%s,'{}')", (user,))
    db.execute("alter role tn_identity_api login")
    capability = NativeCapability(db, role="tn_identity")
    try:
        accounts = PostgresAccountRepository(capability)
        before = db.scalar("select updated_at id from public.profiles where id=%s", (user,))
        first, replay = race(
            lambda: accounts.record_mobile_login(user, session),
            lambda: accounts.record_mobile_login(user, session),
            capability,
        )
        assert first is not None and first == replay
        assert (
            db.scalar(
                "select count(*) id from app_private.mobile_login_receipts where user_id=%s",
                (user,),
            )
            == 1
        )
        assert db.scalar("select updated_at id from public.profiles where id=%s", (user,)) == before
        db.execute("update public.profiles set account_status='LOCKED' where id=%s", (user,))
        assert accounts.record_mobile_login(user, uuid4()) is None
    finally:
        capability.close()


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


@pytest.fixture
def fresh_native(native):
    """Independent synthetic learner/exposure history for each controlled interleaving."""
    add_synthetic_questions(native.db, native.skills, native.expert)
    user = uuid4()
    native.db.execute(
        "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
        (user, psycopg.types.json.Jsonb({"name": "SYNTHETIC CONCURRENCY TEST ONLY"})),
    )
    goal = native.db.execute(
        "insert into app_private.learner_goals(user_id,framework_id) values(%s,%s) returning id",
        (user, native.framework),
    ).fetchone()["id"]
    return SimpleNamespace(**(vars(native) | {"user": user, "goal": goal}))


def wait_for_block(db, waiter, holder):
    """Assert the exact server lock wait, not the probability of a thread schedule."""
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        row = db.execute(
            "select %s=any(pg_blocking_pids(%s)) as blocked", (holder, waiter)
        ).fetchone()
        if row["blocked"]:
            return
        threading.Event().wait(0.01)
    pytest.fail(f"Expected PID {waiter} to be blocked by PID {holder}")


def question_for(e, session):
    item = e.repository.issued(e.db, session.id)
    return next(
        q
        for q in e.repository.candidates(e.db, session.id)
        if q["question_version_id"] == item["question_version_id"]
    )


def retire_sql(q, target):
    if target == "question":
        return (
            "update app_private.question_versions set retired_at=clock_timestamp() where id=%s",
            q["question_version_id"],
        )
    return "update app_private.question_parameters set retired_at=clock_timestamp() where id=%s", q[
        "parameter_id"
    ]


def retire_connection(e, q, target, started, release=None):
    sql, identifier = retire_sql(q, target)
    with psycopg.connect(DSN, autocommit=True, row_factory=dict_row) as c, c.transaction():
        c.execute("set local role tn_content")
        c.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(e.expert),))
        c.execute("set local statement_timeout='8s'")
        assert c.execute("select current_user as name").fetchone()["name"] == "tn_content"
        started["pid"] = c.info.backend_pid
        if release is None:
            started["event"].set()
        c.execute(sql, (identifier,))
        if release is not None:
            started["event"].set()  # UPDATE finished but withdrawal is not committed yet.
            assert release.wait(8)


@pytest.mark.parametrize("target", ["question", "parameter"])
@pytest.mark.parametrize("checkpoint", ["answer", "result"])
def test_assessment_fence_serializes_scoring_and_publication_before_withdrawal(
    fresh_native, monkeypatch, target, checkpoint
):
    e = fresh_native
    s = e.service.start(e.user, e.goal, uuid4())
    s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    q = question_for(e, s)
    reached, release = threading.Event(), threading.Event()
    point = {}
    original = getattr(e.repository, checkpoint)

    def held(c, *args, **kwargs):
        if not reached.is_set():
            point["pid"] = c.info.backend_pid
            reached.set()
            assert release.wait(8)
        return original(c, *args, **kwargs)

    monkeypatch.setattr(e.repository, checkpoint, held)
    started = {"event": threading.Event()}
    with ThreadPoolExecutor(max_workers=2) as pool:
        assessment = pool.submit(
            e.service.answer, e.user, s.id, s.current_item.item_id, "B", uuid4()
        )
        retirement = None
        try:
            assert reached.wait(8)
            retirement = pool.submit(retire_connection, e, q, target, started)
            assert started["event"].wait(8)
            assert started["pid"] != point["pid"]
            wait_for_block(e.db, started["pid"], point["pid"])
        finally:
            release.set()
        final = assessment.result(timeout=10)
        retirement.result(timeout=10)
    assert final.status == "COMPLETED" and final.result_available
    # Withdrawal committed later: immutable published result and original acknowledgement remain.
    assert e.service.get(e.user, s.id).result_available
    assert all(r.status in ("MET", "BELOW") for r in final.results)


@pytest.mark.parametrize("target", ["question", "parameter"])
@pytest.mark.parametrize("previous_answer", [False, True])
def test_withdrawal_commit_before_assessment_blocks_scoring_or_publication(
    fresh_native, monkeypatch, target, previous_answer
):
    e = fresh_native
    s = e.service.start(e.user, e.goal, uuid4())
    q = question_for(e, s)
    if previous_answer:
        s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    reached, release = threading.Event(), threading.Event()
    started = {"event": threading.Event()}
    point = {}
    original = e.repository.lock_evidence

    def entering(c):
        point["pid"] = c.info.backend_pid
        reached.set()
        return original(c)

    monkeypatch.setattr(e.repository, "lock_evidence", entering)
    with ThreadPoolExecutor(max_workers=2) as pool:
        retirement = pool.submit(retire_connection, e, q, target, started, release)
        assessment = None
        try:
            assert started["event"].wait(8)
            assessment = pool.submit(
                e.service.answer, e.user, s.id, s.current_item.item_id, "B", uuid4()
            )
            assert reached.wait(8)
            assert point["pid"] != started["pid"]
            wait_for_block(e.db, point["pid"], started["pid"])
        finally:
            release.set()
        retirement.result(timeout=10)
        if previous_answer:
            final = assessment.result(timeout=10)
            assert (
                final.status == "COMPLETED"
                and final.answered_count == 2
                and not final.result_available
            )
            assert all(r.status == "INSUFFICIENT" and r.theta_hat is None for r in final.results)
        else:
            with pytest.raises(AssessmentError, match="item_withdrawn"):
                assessment.result(timeout=10)
            final = e.service.get(e.user, s.id)
            assert final.answered_count == 0 and not final.result_available
            e.service.transition(e.user, s.id, "cancel", uuid4())


@pytest.mark.parametrize("action", ["answer", "completion", "cancellation"])
def test_get_is_one_read_only_snapshot_during_concurrent_mutation(
    fresh_native, monkeypatch, action
):
    e = fresh_native
    key = uuid4()
    initial = e.service.start(e.user, e.goal, key)
    s = initial
    if action == "completion":
        s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    before = e.service.get(e.user, s.id)
    reached, release = threading.Event(), threading.Event()
    original = e.repository.states
    isolation = {}

    def held(c, identifier):
        if (
            c.execute("show transaction_read_only").fetchone()["transaction_read_only"] == "on"
            and not reached.is_set()
        ):
            isolation["level"] = c.execute("show transaction_isolation").fetchone()[
                "transaction_isolation"
            ]
            reached.set()
            assert release.wait(8)
        return original(c, identifier)

    monkeypatch.setattr(e.repository, "states", held)
    with ThreadPoolExecutor(max_workers=2) as pool:
        read = pool.submit(e.service.get, e.user, s.id)
        try:
            assert reached.wait(8)
            if action == "cancellation":
                after = e.service.transition(e.user, s.id, "cancel", uuid4())
            else:
                after = e.service.answer(e.user, s.id, s.current_item.item_id, "B", uuid4())
        finally:
            release.set()
        served = read.result(timeout=10)
    assert isolation["level"] == "repeatable read"
    assert served == before
    assert e.service.get(e.user, s.id) == after.model_copy(update={"accepted_item_id": None})
    assert e.service.start(e.user, e.goal, key) == initial  # Immutable receipt is NOT a live read.
    if action == "answer":
        e.service.transition(e.user, s.id, "cancel", uuid4())


def test_native_read_only_mode_and_no_content_update_privilege(fresh_native):
    e = fresh_native
    with e.repository.transaction(e.user, read_only=True) as c:
        assert c.execute("show transaction_read_only").fetchone()["transaction_read_only"] == "on"
        row = c.execute("""select
            has_table_privilege(current_user,'app_private.question_versions','UPDATE') as question,
            has_table_privilege(current_user,
                'app_private.question_parameters','UPDATE') as parameter
            """).fetchone()
        assert row == {"question": False, "parameter": False}
    with pytest.raises(DatabaseUnavailable) as error:
        with e.repository.transaction(e.user, read_only=True) as c:
            c.execute("update app_private.assessments set status=status")
    assert isinstance(error.value.__cause__, psycopg.errors.ReadOnlySqlTransaction)


@pytest.mark.parametrize("retirement_first", [False, True])
def test_real_question_retirement_entrypoint_fences_before_for_update(
    fresh_native, monkeypatch, retirement_first
):
    e = fresh_native
    s = e.service.start(e.user, e.goal, uuid4())
    s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    q = question_for(e, s)
    content_db = NativeCapability(e.db, role="tn_content")
    content = QuestionRepository(content_db)
    reached, release, entered = threading.Event(), threading.Event(), threading.Event()
    point = {}
    try:
        if retirement_first:
            original = content._question_lock

            def hold_content(c, *args, **kwargs):
                value = original(c, *args, **kwargs)
                point["holder"] = c.info.backend_pid
                reached.set()
                assert release.wait(8)
                return value

            monkeypatch.setattr(content, "_question_lock", hold_content)
            original_evidence = e.repository.lock_evidence

            def waiting_assessment(c):
                point["waiter"] = c.info.backend_pid
                entered.set()
                original_evidence(c)

            monkeypatch.setattr(e.repository, "lock_evidence", waiting_assessment)
        else:
            original_result = e.repository.result

            def hold_assessment(c, *args, **kwargs):
                point["holder"] = c.info.backend_pid
                reached.set()
                assert release.wait(8)
                return original_result(c, *args, **kwargs)

            monkeypatch.setattr(e.repository, "result", hold_assessment)
            original_transaction = content_db.transaction

            @contextmanager
            def waiting_content(user, **kwargs):
                with original_transaction(user, **kwargs) as c:
                    point["waiter"] = c.info.backend_pid
                    entered.set()
                    yield c

            monkeypatch.setattr(content_db, "transaction", waiting_content)

        def answer():
            return e.service.answer(e.user, s.id, s.current_item.item_id, "B", uuid4())

        def retire():
            return content.retire(e.expert, q["question_version_id"], q["revision"], uuid4())

        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(retire if retirement_first else answer)
            try:
                assert reached.wait(8)
                second = pool.submit(answer if retirement_first else retire)
                assert entered.wait(8)
                wait_for_block(e.db, point["waiter"], point["holder"])
            finally:
                release.set()
            first.result(timeout=10)
            if retirement_first:
                with pytest.raises(AssessmentError, match="item_withdrawn"):
                    second.result(timeout=10)
                assert e.service.get(e.user, s.id).answered_count == 1
                e.service.transition(e.user, s.id, "cancel", uuid4())
            else:
                assert second.result(timeout=10).retired_at is not None
                assert e.service.get(e.user, s.id).result_available
    finally:
        content_db.close()


@pytest.fixture
def diagnosis_native(fresh_native):
    install_diagnosis(fresh_native)
    return fresh_native


@pytest.mark.parametrize("kind", ["replay", "different_keys", "body_conflict"])
def test_native_diagnosis_evidence_updates_exactly_once_under_concurrent_answers(
    diagnosis_native, kind
):
    e = diagnosis_native
    s = e.service.start(e.user, e.goal, uuid4())
    key = uuid4()
    option = "A" if kind == "body_conflict" else "B"
    other_key = uuid4() if kind == "different_keys" else key
    a, b = race(
        lambda: e.service.answer(e.user, s.id, s.current_item.item_id, "B", key),
        lambda: e.service.answer(e.user, s.id, s.current_item.item_id, option, other_key),
        e.repository.database,
    )
    if kind == "replay":
        assert a == b
    else:
        assert sum(not isinstance(x, str) for x in (a, b)) == 1
        assert ("item_not_current" if kind == "different_keys" else "idempotency_conflict") in (
            a,
            b,
        )
    rows = knowledge_rows(e, s.id)
    assert sum(i["posterior"]["answered_count"] for i in rows.values()) == 1
    assert (
        sum(
            st["observation_count"]
            for i in rows.values()
            for st in i["knowledge_diagnosis"]["states"]
        )
        == 1
    )
    assert (
        sum(
            h["evidence_count"]
            for i in rows.values()
            for st in i["knowledge_diagnosis"]["states"]
            for h in st["hypotheses"]
        )
        == 1
    )
    assert (
        e.db.execute(
            "select count(*) as id from app_private.audit_events "
            "where entity_id=%s and action='assessment.answer'",
            (s.id,),
        ).fetchone()["id"]
        == 1
    )
    e.service.transition(e.user, s.id, "cancel", uuid4())


def test_native_failed_transaction_rolls_back_both_posteriors_before_waiting_replay(
    diagnosis_native, monkeypatch
):
    e = diagnosis_native
    s = e.service.start(e.user, e.goal, uuid4())
    key = uuid4()
    reached, release, waiting = threading.Event(), threading.Event(), threading.Event()
    point = {}
    original_record = e.repository.record

    def fail_after_audit(c, *args, **kwargs):
        original_record(c, *args, **kwargs)
        if not reached.is_set():
            point["holder"] = c.info.backend_pid
            reached.set()
            assert release.wait(8)
            raise RuntimeError("SYNTHETIC rollback after answer/posteriors/receipt/audit writes")

    original_lock = e.repository.lock_owner

    def observe_waiter(c, user):
        if reached.is_set():
            point["waiter"] = c.info.backend_pid
            waiting.set()
        return original_lock(c, user)

    monkeypatch.setattr(e.repository, "record", fail_after_audit)
    monkeypatch.setattr(e.repository, "lock_owner", observe_waiter)

    def answer():
        return e.service.answer(e.user, s.id, s.current_item.item_id, "B", key)

    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(answer)
        try:
            assert reached.wait(8)
            second = pool.submit(answer)
            assert waiting.wait(8)
            wait_for_block(e.db, point["waiter"], point["holder"])
        finally:
            release.set()
        with pytest.raises(RuntimeError, match="SYNTHETIC rollback"):
            first.result(timeout=10)
        after = second.result(timeout=10)
    assert after.answered_count == 1
    rows = knowledge_rows(e, s.id)
    assert (
        sum(
            st["observation_count"]
            for i in rows.values()
            for st in i["knowledge_diagnosis"]["states"]
        )
        == 1
    )
    assert (
        e.db.execute(
            "select count(*) as id from app_private.request_receipts "
            "where operation='assessment.answer' and idempotency_key=%s",
            (key,),
        ).fetchone()["id"]
        == 1
    )
    assert (
        e.db.execute(
            "select count(*) as id from app_private.audit_events "
            "where entity_id=%s and action='assessment.answer'",
            (s.id,),
        ).fetchone()["id"]
        == 1
    )
    assert (
        e.db.execute(
            "select count(*) as id from app_private.question_exposures where user_id=%s", (e.user,)
        ).fetchone()["id"]
        == 2
    )
    e.service.transition(e.user, s.id, "cancel", uuid4())


@pytest.mark.parametrize("action", ["answer", "completion", "cancellation"])
def test_native_get_snapshot_stays_consistent_with_activated_diagnosis(
    diagnosis_native, monkeypatch, action
):
    e = diagnosis_native
    s = e.service.start(e.user, e.goal, uuid4())
    if action == "completion":
        for _ in range(3):
            s = e.service.answer(e.user, s.id, s.current_item.item_id, "B", uuid4())
    before = e.service.get(e.user, s.id)
    reached, release = threading.Event(), threading.Event()
    original = e.repository.states

    def held(c, identifier):
        if (
            c.execute("show transaction_read_only").fetchone()["transaction_read_only"] == "on"
            and not reached.is_set()
        ):
            reached.set()
            assert release.wait(8)
        return original(c, identifier)

    monkeypatch.setattr(e.repository, "states", held)
    with ThreadPoolExecutor(max_workers=2) as pool:
        read = pool.submit(e.service.get, e.user, s.id)
        try:
            assert reached.wait(8)
            if action == "cancellation":
                after = e.service.transition(e.user, s.id, "cancel", uuid4())
            else:
                after = e.service.answer(e.user, s.id, s.current_item.item_id, "B", uuid4())
        finally:
            release.set()
        assert read.result(timeout=10) == before
    assert e.service.get(e.user, s.id) == after.model_copy(update={"accepted_item_id": None})
    if action == "answer":
        e.service.transition(e.user, s.id, "cancel", uuid4())


@pytest.mark.parametrize("target", ["question", "parameter"])
@pytest.mark.parametrize("withdrawal_first", [False, True])
def test_native_diagnosis_preserves_withdrawal_publication_fence(
    diagnosis_native, monkeypatch, target, withdrawal_first
):
    e = diagnosis_native
    s = e.service.start(e.user, e.goal, uuid4())
    previous = question_for(e, s)
    for _ in range(3):
        s = e.service.answer(e.user, s.id, s.current_item.item_id, "B", uuid4())
    reached, release = threading.Event(), threading.Event()
    started = {"event": threading.Event()}
    point = {}
    if withdrawal_first:
        original = e.repository.lock_evidence

        def entering(c):
            point["pid"] = c.info.backend_pid
            reached.set()
            return original(c)

        monkeypatch.setattr(e.repository, "lock_evidence", entering)
    else:
        original = e.repository.result

        def held(c, *args, **kwargs):
            if not reached.is_set():
                point["pid"] = c.info.backend_pid
                reached.set()
                assert release.wait(8)
            return original(c, *args, **kwargs)

        monkeypatch.setattr(e.repository, "result", held)
    with ThreadPoolExecutor(max_workers=2) as pool:
        retirement = None
        assessment = None
        try:
            if withdrawal_first:
                retirement = pool.submit(retire_connection, e, previous, target, started, release)
                assert started["event"].wait(8)
                assessment = pool.submit(
                    e.service.answer, e.user, s.id, s.current_item.item_id, "B", uuid4()
                )
                assert reached.wait(8)
                wait_for_block(e.db, point["pid"], started["pid"])
            else:
                assessment = pool.submit(
                    e.service.answer, e.user, s.id, s.current_item.item_id, "B", uuid4()
                )
                assert reached.wait(8)
                retirement = pool.submit(retire_connection, e, previous, target, started)
                assert started["event"].wait(8)
                wait_for_block(e.db, started["pid"], point["pid"])
        finally:
            release.set()
        final = assessment.result(timeout=10)
        retirement.result(timeout=10)
    assert final.status == "COMPLETED" and final.answered_count == 4
    assert final.result_available is (not withdrawal_first)
    rows = e.db.execute(
        "select diagnosis_snapshot from app_private.skill_results where assessment_id=%s", (s.id,)
    ).fetchall()
    assert all(
        row["diagnosis_snapshot"]["knowledge_diagnosis"]["evidence_valid_at_publication"]
        is (not withdrawal_first)
        for row in rows
    )
    assert all(
        not h["publication_eligible"]
        for r in rows
        for m in r["diagnosis_snapshot"]["knowledge_diagnosis"]["models"]
        for h in m["hypotheses"]
    )
    assert e.service.get(e.user, s.id).result_available is (not withdrawal_first)


@pytest.mark.parametrize("edit", ["stem", "options"])
def test_native_attested_mapping_blocks_reedited_same_version_content(fresh_native, edit):
    from test_diagnosis_content_scope import approve, mutable_question

    from app.questions.schemas import QuestionUpdate

    e = fresh_native
    content = NativeCapability(e.db, role="tn_content")
    try:
        repo, body, q = mutable_question(e, content)
        old_hash = q.content_hash
        changes = (
            {"stem": "SYNTHETIC native edited stem"}
            if edit == "stem"
            else {
                "options": [
                    {"id": "A", "text": "SYNTHETIC native changed alpha"},
                    {"id": "B", "text": "SYNTHETIC native changed beta"},
                ]
            }
        )
        edited = repo.update(
            e.expert,
            q.id,
            QuestionUpdate(
                **(
                    body.model_dump(exclude={"family_key"})
                    | changes
                    | {"expected_revision": q.revision}
                )
            ),
            uuid4(),
        )
        approved = approve(e, repo, edited)
        assert approved.id == q.id and approved.family_key == q.family_key
        assert {o.id for o in approved.options} == {o.id for o in q.options}
        assert approved.content_hash != old_hash

        def stale(raw):
            for mapping in raw["questions"]:
                if mapping["question_version_id"] == str(q.id):
                    mapping["content_hash"] = old_hash

        install_diagnosis(e, transform=stale)
        with pytest.raises(AssessmentError, match="diagnosis_configuration_invalid"):
            e.service.start(e.user, e.goal, uuid4())
        assert (
            e.db.execute(
                "select count(*) as id from app_private.assessments where goal_id=%s", (e.goal,)
            ).fetchone()["id"]
            == 0
        )
    finally:
        content.close()


def test_native_distinct_shared_and_unmodelled_frameworks_use_one_config(fresh_native):
    from test_diagnosis_content_scope import multiple_frameworks

    e = fresh_native
    f = multiple_frameworks(e)
    for user, goal, expected in [
        (e.user, e.goal, {"SYNTHETIC-private-a", "SYNTHETIC-shared"}),
        (f.ub, f.gb, {"SYNTHETIC-private-b", "SYNTHETIC-shared"}),
        (f.uc, f.gc, set()),
    ]:
        s = e.service.start(user, goal, uuid4())
        scope = e.repository.session(e.db, s.id)["scope_snapshot"]
        assert scope["config_id"] == str(e.config)
        assert set(scope["knowledge_diagnosis"]["active_model_ids"]) == expected
        after = e.service.answer(user, s.id, s.current_item.item_id, "B", uuid4())
        assert after.answered_count == 1 and e.service.get(user, s.id).answered_count == 1
        e.service.transition(user, s.id, "cancel", uuid4())


@pytest.mark.parametrize("kind", ["replay", "different_keys", "body_conflict"])
def test_native_gacat_concurrent_answer_regression(diagnosis_native, kind):
    from adaptive_fixture import install_adaptive

    install_adaptive(diagnosis_native)
    test_native_diagnosis_evidence_updates_exactly_once_under_concurrent_answers(
        diagnosis_native, kind
    )


def test_native_gacat_controlled_rollback_and_waiting_replay(diagnosis_native, monkeypatch):
    from adaptive_fixture import install_adaptive

    install_adaptive(diagnosis_native)
    test_native_failed_transaction_rolls_back_both_posteriors_before_waiting_replay(
        diagnosis_native, monkeypatch
    )


@pytest.mark.parametrize("action", ["answer", "completion", "cancellation"])
def test_native_gacat_repeatable_read_regression(diagnosis_native, monkeypatch, action):
    from adaptive_fixture import install_adaptive

    install_adaptive(diagnosis_native)
    test_native_get_snapshot_stays_consistent_with_activated_diagnosis(
        diagnosis_native, monkeypatch, action
    )


@pytest.mark.parametrize("target", ["question", "parameter"])
@pytest.mark.parametrize("withdrawal_first", [False, True])
def test_native_gacat_controlled_publication_withdrawal(
    diagnosis_native, monkeypatch, target, withdrawal_first
):
    from adaptive_fixture import install_adaptive

    install_adaptive(diagnosis_native)
    test_native_diagnosis_preserves_withdrawal_publication_fence(
        diagnosis_native, monkeypatch, target, withdrawal_first
    )


@pytest.mark.parametrize("target", ["question", "parameter"])
def test_native_gacat_issuance_fence_before_withdrawal(diagnosis_native, monkeypatch, target):
    from adaptive_fixture import install_adaptive

    e = diagnosis_native
    install_adaptive(e)
    reached, release = threading.Event(), threading.Event()
    point = {}
    original = e.repository.issue

    def held(c, identifier, q, now, trace):
        point.update(pid=c.info.backend_pid, q=q)
        reached.set()
        assert release.wait(8)
        return original(c, identifier, q, now, trace)

    monkeypatch.setattr(e.repository, "issue", held)
    started = {"event": threading.Event()}
    with ThreadPoolExecutor(max_workers=2) as pool:
        issuance = pool.submit(e.service.start, e.user, e.goal, uuid4())
        try:
            assert reached.wait(8)
            retirement = pool.submit(retire_connection, e, point["q"], target, started)
            assert started["event"].wait(8)
            wait_for_block(e.db, started["pid"], point["pid"])
        finally:
            release.set()
        s = issuance.result(timeout=10)
        retirement.result(timeout=10)
    assert s.current_item and s.answered_count == 0
    # Issued before effective withdrawal. Subsequent answer must not score retired evidence.
    with pytest.raises(AssessmentError, match="item_withdrawn"):
        e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    assert e.service.get(e.user, s.id).answered_count == 0
    e.service.transition(e.user, s.id, "cancel", uuid4())


@pytest.fixture
def ai_native(fresh_native):
    from ai_fixture import setup_ai

    e = fresh_native
    e.db.execute("alter role tn_agents_api login; alter role tn_rag_api login")
    result = setup_ai(
        e.db, lambda db, role="tn_assessment": NativeCapability(db, role=role), base=e
    )
    try:
        yield result
    finally:
        # Preserve history but isolate ACTIVE source scope between shared-DB native cases.
        for source_id in getattr(result, "ai_source_ids", []):
            result.db.execute(
                "update app_private.source_versions set status='RETIRED' "
                "where id=%s and status='ACTIVE'",
                (source_id,),
            )
        result.agents_db.close()
        result.rag_db.close()


def test_native_ai_one_claim_skips_locked_job(ai_native, monkeypatch):
    from ai_fixture import request

    e = ai_native
    e.ai.create(e.user, request(e), uuid4())
    reached, release = threading.Event(), threading.Event()
    original = e.ai.audit
    point = {}

    def hold(c, user, identifier, action, metadata):
        original(c, user, identifier, action, metadata)
        if action == "ai.claim" and not reached.is_set():
            point["holder"] = c.info.backend_pid
            reached.set()
            assert release.wait(8)

    monkeypatch.setattr(e.ai, "audit", hold)
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(e.ai.claim, e.user)
        try:
            assert reached.wait(8)
            assert pool.submit(e.ai.claim, e.user).result(timeout=4) is None
        finally:
            release.set()
        claimed = first.result(timeout=8)
    assert claimed["attempt_count"] == 1
    assert len(e.agents_db.pids) >= 2
    e.ai.finalize(e.user, claimed, {"status": "FAILED", "error": "SYNTHETIC cleanup"})


def test_native_ai_budget_serialization_two_create_requests(fresh_native, monkeypatch):
    from ai_fixture import request, setup_ai

    e = fresh_native
    e.db.execute("alter role tn_agents_api login; alter role tn_rag_api login")
    e = setup_ai(
        e.db,
        lambda db, role="tn_assessment": NativeCapability(db, role=role),
        base=e,
        user_quota_units=1.0,
    )
    reached, release = threading.Event(), threading.Event()
    point = {}
    original = e.ai.audit

    def hold(c, user, identifier, action, metadata):
        original(c, user, identifier, action, metadata)
        if action == "ai.create" and not reached.is_set():
            point["holder"] = c.info.backend_pid
            reached.set()
            assert release.wait(8)

    monkeypatch.setattr(e.ai, "audit", hold)
    try:
        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(e.ai.create, e.user, request(e), uuid4())
            try:
                assert reached.wait(8)
                second = pool.submit(e.ai.create, e.user, request(e), uuid4())
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline:
                    blocked = e.db.execute(
                        "select pid from pg_stat_activity where %s=any(pg_blocking_pids(pid))",
                        (point["holder"],),
                    ).fetchall()
                    if blocked:
                        break
                    threading.Event().wait(0.01)
                assert blocked
            finally:
                release.set()
            first.result(timeout=8)
            from app.agents.service import AIError

            with pytest.raises(AIError, match="ai_budget_conflict"):
                second.result(timeout=8)
        assert (
            e.db.scalar(
                "select count(*) as id from app_private.ai_runs where goal_id=%s", (e.goal,)
            )
            == 1
        )
        claimed = e.ai.claim(e.user)
        e.ai.finalize(e.user, claimed, {"status": "FAILED", "error": "SYNTHETIC cleanup"})
    finally:
        e.agents_db.close()
        e.rag_db.close()


def test_native_ai_live_request_holds_no_db_transaction(ai_native):
    from ai_fixture import chunks, question, request, source

    e = ai_native
    source(e)
    refs = chunks(e)
    original = e.provider.generate
    e.provider.outputs = [question(e, refs)]

    def checked(*args, **kwargs):
        for pid in e.agents_db.pids:
            state = e.db.execute(
                "select state,xact_start from pg_stat_activity where pid=%s", (pid,)
            ).fetchone()
            assert state["state"] == "idle" and state["xact_start"] is None
        return original(*args, **kwargs)

    e.provider.generate = checked
    e.ai.create(e.user, request(e), uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"


@pytest.mark.parametrize("withdrawal_first", [False, True])
def test_native_ai_source_withdrawal_finalization_fence(ai_native, monkeypatch, withdrawal_first):
    from ai_fixture import chunks, question, request, source

    from app.agents.graph import AgentGraph

    e = ai_native
    src, _, _ = source(e)
    e.provider.outputs = [question(e, chunks(e))]
    e.ai.create(e.user, request(e), uuid4())
    claimed = e.ai.claim(e.user)
    result = AgentGraph(e.provider, e.ai.retrieval, e.policy).run(
        e.user, claimed["request_data"]["context"], claimed["request_data"]["request"], 30
    )
    reached, release = threading.Event(), threading.Event()
    point = {}

    def withdraw():
        with psycopg.connect(DSN, autocommit=True, row_factory=dict_row) as c, c.transaction():
            c.execute("set local role tn_content")
            c.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(e.expert),))
            point["withdraw_pid"] = c.info.backend_pid
            if not withdrawal_first:
                reached.set()
            c.execute(
                "update app_private.source_versions set status='RETIRED' where id=%s", (src["id"],)
            )
            if withdrawal_first:
                reached.set()
                assert release.wait(8)

    original = e.ai.authorize

    def observe(c):
        point["final_pid"] = c.info.backend_pid
        if not withdrawal_first:
            # Hold the shared source fence at finalization, before the source snapshot read.
            c.execute("select pg_advisory_xact_lock_shared(247,8)")
            reached.set()
            assert release.wait(8)
        return original(c)

    monkeypatch.setattr(e.ai, "authorize", observe)
    try:
        with ThreadPoolExecutor(max_workers=2) as pool:
            if withdrawal_first:
                retired = pool.submit(withdraw)
                assert reached.wait(8)
                final = pool.submit(e.ai.finalize, e.user, claimed, result)
                deadline = time.monotonic() + 5
                while "final_pid" not in point and time.monotonic() < deadline:
                    threading.Event().wait(0.01)
                try:
                    wait_for_block(e.db, point["final_pid"], point["withdraw_pid"])
                finally:
                    release.set()
            else:
                final = pool.submit(e.ai.finalize, e.user, claimed, result)
                assert reached.wait(8)
                # Separate event, since finalize has already announced reaching its fence.
                retired = pool.submit(withdraw)
                deadline = time.monotonic() + 5
                while "withdraw_pid" not in point and time.monotonic() < deadline:
                    threading.Event().wait(0.01)
                try:
                    wait_for_block(e.db, point["withdraw_pid"], point["final_pid"])
                finally:
                    release.set()
            completed = final.result(timeout=10)
            retired.result(timeout=10)
        assert completed.status == ("FAILED" if withdrawal_first else "SUCCEEDED")
        assert e.db.scalar(
            "select count(*) as id from app_private.question_versions where ai_run_id=%s",
            (claimed["id"],),
        ) == (0 if withdrawal_first else 1)
    finally:
        release.set()


def test_native_ai_stale_lease_recovery_and_no_broad_bank_privilege(ai_native):
    from ai_fixture import request

    from app.agents.service import AIError

    e = ai_native
    job = e.ai.create(e.user, request(e), uuid4())
    old = e.ai.claim(e.user)
    e.db.execute(
        "update app_private.ai_runs set "
        "lease_until=clock_timestamp()-interval '1 second' where id=%s",
        (job.id,),
    )
    new = e.ai.claim(e.user)
    with pytest.raises(AIError, match="stale_ai_lease"):
        e.ai.finalize(e.user, old, {"status": "FAILED"})
    assert new["attempt_count"] == 2
    e.ai.finalize(e.user, new, {"status": "FAILED", "error": "SYNTHETIC cleanup"})
    with e.agents_db.transaction(e.user) as c:
        assert (
            c.execute(
                "select has_table_privilege('tn_agents','app_private.skill_re"
                "sults','UPDATE') as allowed"
            ).fetchone()["allowed"]
            is False
        )
        assert (
            c.execute(
                "select has_table_privilege('tn_agents','app_private.question"
                "_versions','SELECT') as allowed"
            ).fetchone()["allowed"]
            is False
        )
        assert (
            c.execute(
                "select has_table_privilege('tn_agents','app_private.question"
                "_versions','INSERT') as allowed"
            ).fetchone()["allowed"]
            is False
        )


def test_native_ai_crashed_worker_recovers_after_real_lease_expiry(fresh_native):
    from ai_fixture import request, setup_ai

    from app.agents.service import AIError

    e = fresh_native
    e.db.execute("alter role tn_agents_api login; alter role tn_rag_api login")
    e = setup_ai(
        e.db,
        lambda db, role="tn_assessment": NativeCapability(db, role=role),
        base=e,
        lease_seconds=1,
    )
    try:
        e.ai.create(e.user, request(e), uuid4())
        old = e.ai.claim(e.user)
        # No deadline/lease UPDATE in this test: advance real DB time past the short lease.
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            if e.db.execute(
                "select clock_timestamp()>%s as expired", (old["lease_until"],)
            ).fetchone()["expired"]:
                break
            threading.Event().wait(0.02)
        assert e.db.execute(
            "select clock_timestamp()<%s as live", (old["deadline_at"],)
        ).fetchone()["live"]
        new = e.ai.claim(e.user)
        assert new and new["attempt_count"] == 2 and new["lease_token"] != old["lease_token"]
        with pytest.raises(AIError, match="stale_ai_lease"):
            e.ai.finalize(e.user, old, {"status": "FAILED"})
        e.ai.finalize(e.user, new, {"status": "FAILED", "error": "SYNTHETIC cleanup"})
    finally:
        e.agents_db.close()
        e.rag_db.close()


def prepared_ai_result(e):
    from ai_fixture import chunks, question, request, source

    from app.agents.graph import AgentGraph

    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    e.ai.create(e.user, request(e), uuid4())
    claimed = e.ai.claim(e.user)
    result = AgentGraph(e.provider, e.ai.retrieval, e.policy).run(
        e.user, claimed["request_data"]["context"], claimed["request_data"]["request"], 30
    )
    assert result["status"] == "SUCCEEDED"
    return claimed, result


@pytest.mark.parametrize("retirement_first", [True, False])
def test_native_ai_policy_retirement_finalization_both_orders(
    ai_native, monkeypatch, retirement_first
):
    e = ai_native
    claimed, result = prepared_ai_result(e)
    reached, release = threading.Event(), threading.Event()
    point = {}
    original = e.ai.authorize

    def observe(c):
        point["final"] = c.info.backend_pid
        if not retirement_first:
            c.execute("select pg_advisory_xact_lock_shared(247,9)")
            reached.set()
            assert release.wait(8)
        original(c)

    def retire():
        with psycopg.connect(DSN, autocommit=True, row_factory=dict_row) as c, c.transaction():
            # Isolated fixture operator; capability checks below verify agents cannot do this.
            point["retire"] = c.info.backend_pid
            c.execute(
                "update app_private.operation_configs set status='RETIRED' where id=%s",
                (e.operation_config,),
            )
            if retirement_first:
                reached.set()
                assert release.wait(8)

    monkeypatch.setattr(e.ai, "authorize", observe)
    with ThreadPoolExecutor(max_workers=2) as pool:
        try:
            first = pool.submit(
                retire if retirement_first else e.ai.finalize,
                *(() if retirement_first else (e.user, claimed, result)),
            )
            assert reached.wait(8)
            second = pool.submit(
                e.ai.finalize if retirement_first else retire,
                *((e.user, claimed, result) if retirement_first else ()),
            )
            waiter, holder = ("final", "retire") if retirement_first else ("retire", "final")
            deadline = time.monotonic() + 5
            while waiter not in point and time.monotonic() < deadline:
                threading.Event().wait(0.01)
            wait_for_block(e.db, point[waiter], point[holder])
        finally:
            release.set()
        values = [first.result(timeout=10), second.result(timeout=10)]
    done = values[1 if retirement_first else 0]
    assert done.status == ("FAILED" if retirement_first else "SUCCEEDED")
    assert e.db.scalar(
        "select count(*) as id from app_private.question_versions where ai_run_id=%s",
        (claimed["id"],),
    ) == (0 if retirement_first else 1)
    historical = e.db.execute(
        "select * from app_private.ai_runs where id=%s", (claimed["id"],)
    ).fetchone()
    monkeypatch.setattr(e.ai, "authorize", original)
    assert e.ai.get(e.user, claimed["id"]).result is None
    assert (
        e.db.execute("select * from app_private.ai_runs where id=%s", (claimed["id"],)).fetchone()
        == historical
    )
    assert not e.db.execute(
        "select has_table_privilege('tn_agents','app_private.operation_configs','UPDATE') as ok"
    ).fetchone()["ok"]


def test_native_ai_duplicate_jobs_both_terminal_with_usage_and_audit(ai_native, monkeypatch):
    from ai_fixture import request

    e = ai_native
    first_claim, result = prepared_ai_result(e)
    e.ai.create(e.user, request(e), uuid4())
    second_claim = e.ai.claim(e.user)
    from app.agents.graph import AgentGraph

    e.provider.outputs = [result["output"]]
    second_result = AgentGraph(e.provider, e.ai.retrieval, e.policy).run(
        e.user, second_claim["request_data"]["context"], second_claim["request_data"]["request"], 30
    )
    assert second_result["status"] == "SUCCEEDED"
    reached, release = threading.Event(), threading.Event()
    point = {}
    original_audit, original_lease = e.ai.audit, e.ai.check_lease

    def record(c, row, claimed):
        point[str(claimed["id"])] = c.info.backend_pid
        original_lease(c, row, claimed)

    def hold(c, user, identifier, action, metadata):
        original_audit(c, user, identifier, action, metadata)
        if action == "ai.finalize" and str(identifier) == str(first_claim["id"]):
            reached.set()
            assert release.wait(8)

    monkeypatch.setattr(e.ai, "audit", hold)
    monkeypatch.setattr(e.ai, "check_lease", record)
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(e.ai.finalize, e.user, first_claim, result)
        try:
            assert reached.wait(8)
            second = pool.submit(e.ai.finalize, e.user, second_claim, second_result)
            deadline = time.monotonic() + 5
            while str(second_claim["id"]) not in point and time.monotonic() < deadline:
                threading.Event().wait(0.01)
            wait_for_block(e.db, point[str(second_claim["id"])], point[str(first_claim["id"])])
        finally:
            release.set()
        assert first.result(timeout=10).status == "SUCCEEDED"
        failed = second.result(timeout=10)
        assert failed.status == "FAILED" and failed.error_code == "duplicate_question"
    ids = [first_claim["id"], second_claim["id"]]
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_versions where "
            "ai_run_id=any(%s::uuid[])",
            (ids,),
        )
        == 1
    )
    for identifier in ids:
        row = e.db.execute(
            "select status,usage_data from app_private.ai_runs where id=%s", (identifier,)
        ).fetchone()
        assert row["status"] in ("SUCCEEDED", "FAILED") and row["usage_data"]["output_tokens"] == 20
        assert (
            e.db.scalar(
                "select count(*) as id from app_private.audit_events where entity_id=%s "
                "and action='ai.finalize'",
                (identifier,),
            )
            == 1
        )
    assert len([x for x in e.provider.calls if x["operation"] == "generate"]) == 2
    assert e.ai.work_once(e.user) is None


@pytest.mark.parametrize("author_first", [True, False])
def test_native_ai_duplicate_with_content_authoring_both_orders(
    ai_native, monkeypatch, author_first
):
    e = ai_native
    claimed, result = prepared_ai_result(e)
    stem = result["output"]["stem"]
    reached, release = threading.Event(), threading.Event()
    point = {}
    original_audit, original_lease = e.ai.audit, e.ai.check_lease

    def record(c, row, token):
        point["final"] = c.info.backend_pid
        original_lease(c, row, token)

    def hold(c, user, identifier, action, metadata):
        original_audit(c, user, identifier, action, metadata)
        if action == "ai.finalize" and not author_first:
            reached.set()
            assert release.wait(8)

    def author():
        with psycopg.connect(DSN, autocommit=True, row_factory=dict_row) as c, c.transaction():
            point["author"] = c.info.backend_pid
            c.execute("set local role tn_content")
            c.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(e.expert),))
            c.execute(
                "insert into "
                "app_private.question_versions(question_key,version,family_key,skill_id,level,"
                "technologies,kind,origin,stem,options,correct_option,explanation,"
                "content_hash,created_by) "
                "select "
                "gen_random_uuid(),1,gen_random_uuid(),skill_id,level,technologies,kind,'EXPERT',"
                "%s,options,correct_option,explanation,content_hash,%s "
                "from app_private.question_versions where id=%s",
                (stem, e.expert, e.questions[0][0]),
            )
            if author_first:
                reached.set()
                assert release.wait(8)

    monkeypatch.setattr(e.ai, "audit", hold)
    monkeypatch.setattr(e.ai, "check_lease", record)
    with ThreadPoolExecutor(max_workers=2) as pool:
        try:
            first = pool.submit(
                author if author_first else e.ai.finalize,
                *(() if author_first else (e.user, claimed, result)),
            )
            assert reached.wait(8)
            second = pool.submit(
                e.ai.finalize if author_first else author,
                *((e.user, claimed, result) if author_first else ()),
            )
            waiter, holder = ("final", "author") if author_first else ("author", "final")
            deadline = time.monotonic() + 5
            while waiter not in point and time.monotonic() < deadline:
                threading.Event().wait(0.01)
            wait_for_block(e.db, point[waiter], point[holder])
        finally:
            release.set()
        if author_first:
            first.result(timeout=10)
            done = second.result(timeout=10)
            assert done.status == "FAILED" and done.error_code == "duplicate_question"
        else:
            assert first.result(timeout=10).status == "SUCCEEDED"
            with pytest.raises(
                psycopg.errors.CheckViolation, match="Exact duplicate of AI candidate"
            ):
                second.result(timeout=10)
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_versions where stem=%s", (stem,)
        )
        == 1
    )


@pytest.fixture
def learning_native(fresh_native):
    from learning_fixture import setup_learning

    e = fresh_native
    e.db.execute(
        "alter role tn_agents_api login; alter role tn_rag_api login; alter role "
        "tn_learning_api login; alter role tn_ai_maintenance_api login"
    )
    result = setup_learning(
        e.db, lambda db, role="tn_assessment": NativeCapability(db, role=role), base=e
    )
    result.maintenance = NativeCapability(e.db, role="tn_ai_maintenance")
    try:
        yield result
    finally:
        for sid in result.ai_source_ids:
            result.db.execute(
                "update app_private.source_versions set status='RETIRED' where id=%s and "
                "status='ACTIVE'",
                (sid,),
            )
        for database in (
            result.learning_db,
            result.content_db,
            result.agents_db,
            result.rag_db,
            result.maintenance,
        ):
            database.close()


def controlled_learning_commands(e, monkeypatch, first, second, action):
    reached, release = threading.Event(), threading.Event()
    point = {}
    pids = []
    audit, authorize = e.learning.audit, e.learning.authorize

    def auth(c):
        pids.append(c.info.backend_pid)
        return authorize(c)

    def held(c, user, operation, result, hashed):
        audit(c, user, operation, result, hashed)
        if operation == action and not reached.is_set():
            point["holder"] = c.info.backend_pid
            reached.set()
            assert release.wait(10)

    monkeypatch.setattr(e.learning, "authorize", auth)
    monkeypatch.setattr(e.learning, "audit", held)
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(first)
        try:
            assert reached.wait(10)
            b = pool.submit(second)
            deadline = time.monotonic() + 5
            while len(pids) < 2 and time.monotonic() < deadline:
                threading.Event().wait(0.01)
            assert len(pids) >= 2
            wait_for_block(e.db, pids[-1], point["holder"])
        finally:
            release.set()
        value = a.result(timeout=10)
    assert len(e.learning_db.pids) >= 2
    return value, b


def test_native_learning_materialization_is_unique_under_race(learning_native, monkeypatch):
    from learning_fixture import plan_output

    e = learning_native
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_plan(e.user, e.goal, e.assessment, uuid4())
    assert e.ai.work_once(e.user).status == "SUCCEEDED"
    first, second = controlled_learning_commands(
        e,
        monkeypatch,
        lambda: e.learning.materialize(e.user, job.id, uuid4()),
        lambda: e.learning.materialize(e.user, job.id, uuid4()),
        "learning.materialize",
    )
    assert first["id"] == second.result()["id"]
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.learning_plans where ai_run_id=%s", (job.id,)
        )
        == 1
    )


def test_native_learning_two_confirmations_leave_one_active(learning_native, monkeypatch):
    from learning_fixture import make_plan

    from app.learning.service import LearningError

    e = learning_native
    a = make_plan(e)
    b = make_plan(e)
    first, second = controlled_learning_commands(
        e,
        monkeypatch,
        lambda: e.learning.transition(e.user, a["id"], "confirm", uuid4()),
        lambda: e.learning.transition(e.user, b["id"], "confirm", uuid4()),
        "learning.confirm",
    )
    assert first["status"] == "ACTIVE"
    with pytest.raises(LearningError) as err:
        second.result()
    assert err.value.code in ("context_changed", "plan_parent_changed")
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.learning_plans where goal_id=%s and "
            "status='ACTIVE'",
            (e.goal,),
        )
        == 1
    )


@pytest.mark.parametrize("same_key", [True, False])
def test_native_practice_answer_race_is_atomic_and_idempotent(
    learning_native, monkeypatch, same_key
):
    from learning_fixture import confirmed_plan, generated_practice

    from app.learning.service import LearningError

    e = learning_native
    plan = confirmed_plan(e)
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    key = uuid4()
    before = e.db.execute(
        "select * from app_private.assessment_skill_states where assessment_id=%s order "
        "by skill_id",
        (e.assessment,),
    ).fetchall()
    a, b = controlled_learning_commands(
        e,
        monkeypatch,
        lambda: e.learning.practice.answer(e.user, item["id"], "A", key),
        lambda: e.learning.practice.answer(e.user, item["id"], "A", key if same_key else uuid4()),
        "practice.answer",
    )
    if same_key:
        assert a == b.result()
    else:
        with pytest.raises(LearningError, match="practice_item_not_issued"):
            b.result()
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.question_exposures where "
            "context_id=%s and kind='SOLUTION'",
            (item["id"],),
        )
        == 1
    )
    assert (
        e.db.execute(
            "select * from app_private.assessment_skill_states where assessment_id=%s "
            "order by skill_id",
            (e.assessment,),
        ).fetchall()
        == before
    )
    assert e.learning.get(e.user, plan["id"])["tasks"][1]["progress"]["answered"] == 1


@pytest.mark.parametrize("withdraw_first", [True, False])
def test_native_practice_answer_source_withdrawal_both_orders(
    learning_native, monkeypatch, withdraw_first
):
    from learning_fixture import confirmed_plan, generated_practice

    from app.learning.service import LearningError

    e = learning_native
    plan = confirmed_plan(e)
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    _, task = generated_practice(e, plan)
    item = e.learning.practice.issue(e.user, task["id"], uuid4())
    reached, release = threading.Event(), threading.Event()
    point = {}
    original = e.learning.authorize

    def retire():
        with psycopg.connect(DSN, autocommit=True, row_factory=dict_row) as c, c.transaction():
            c.execute("set local role tn_content")
            c.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(e.expert),))
            point["retire"] = c.info.backend_pid
            c.execute(
                "update app_private.source_versions set status='RETIRED' where id=%s",
                (e.ai_source_ids[0],),
            )
            if withdraw_first:
                reached.set()
                assert release.wait(10)

    def auth(c):
        point["answer"] = c.info.backend_pid
        if not withdraw_first:
            c.execute("select pg_advisory_xact_lock_shared(247,8)")
            reached.set()
            assert release.wait(10)
        return original(c)

    monkeypatch.setattr(e.learning, "authorize", auth)
    with ThreadPoolExecutor(max_workers=2) as pool:
        try:
            a = pool.submit(
                retire if withdraw_first else e.learning.practice.answer,
                *(() if withdraw_first else (e.user, item["id"], "A", uuid4())),
            )
            assert reached.wait(10)
            b = pool.submit(
                e.learning.practice.answer if withdraw_first else retire,
                *((e.user, item["id"], "A", uuid4()) if withdraw_first else ()),
            )
            waiter, holder = ("answer", "retire") if withdraw_first else ("retire", "answer")
            deadline = time.monotonic() + 5
            while waiter not in point and time.monotonic() < deadline:
                threading.Event().wait(0.01)
            wait_for_block(e.db, point[waiter], point[holder])
        finally:
            release.set()
        if withdraw_first:
            a.result(timeout=10)
            with pytest.raises(LearningError, match="source_withdrawn"):
                b.result(timeout=10)
        else:
            assert a.result(timeout=10)["feedback"]["is_correct"] is True
            b.result(timeout=10)
    monkeypatch.setattr(e.learning, "authorize", original)
    assert e.db.scalar(
        "select count(*) as id from app_private.question_exposures where context_id=%s "
        "and kind='SOLUTION'",
        (item["id"],),
    ) == (0 if withdraw_first else 1)
    if not withdraw_first:
        assert e.learning.practice.get(e.user, item["id"])["evidence_current"] is False


def test_native_scheduler_skips_claim_locked_by_another_scheduler(learning_native, monkeypatch):
    from learning_fixture import plan_output

    from app.agents.worker import Scheduler

    e = learning_native
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_plan(e.user, e.goal, e.assessment, uuid4())
    reached, release = threading.Event(), threading.Event()
    original = e.ai.audit

    def held(c, user, identifier, action, metadata):
        original(c, user, identifier, action, metadata)
        if action == "ai.claim":
            reached.set()
            assert release.wait(10)

    monkeypatch.setattr(e.ai, "audit", held)
    scheduler = Scheduler(e.maintenance, e.ai, batch_size=10, concurrency=1)
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(scheduler.tick)
        try:
            assert reached.wait(10)
            second = pool.submit(scheduler.tick).result(timeout=5)
            assert second["outcomes"] == []
        finally:
            release.set()
        assert first.result(timeout=10)["outcomes"] == ["SUCCEEDED"]
    assert len([c for c in e.provider.calls if c["operation"] == "generate"]) == 1
    assert (
        e.db.execute(
            "select attempt_count from app_private.ai_runs where id=%s", (job.id,)
        ).fetchone()["attempt_count"]
        == 1
    )


def test_native_ingestion_concurrency_quota_precedes_external_request(learning_native, monkeypatch):
    from ai_fixture import source
    from test_worker_ingestion import replace_ingestion_policy

    e = learning_native
    replace_ingestion_policy(e, global_concurrency=1)
    reached, release = threading.Event(), threading.Event()
    original = e.provider.embed

    def held(*args, **kwargs):
        reached.set()
        assert release.wait(10)
        return original(*args, **kwargs)

    monkeypatch.setattr(e.provider, "embed", held)
    before = len(e.provider.calls)
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(source, e)
        try:
            assert reached.wait(10)
            with pytest.raises(DatabaseUnavailable) as err:
                pool.submit(source, e).result(timeout=5)
            assert "concurrent reservation" in str(err.value.__cause__).lower()
        finally:
            release.set()
        assert first.result(timeout=10)[0]["status"] == "READY"
    assert len(e.provider.calls) == before + 1


def test_native_locked_owner_inflight_job_is_cleaned_without_context_access(
    learning_native, monkeypatch
):
    from learning_fixture import plan_output

    from app.agents.service import AIError
    from app.agents.worker import SYSTEM_ACTOR

    e = learning_native
    e.provider.outputs = [plan_output(e)]
    job = e.learning.request_plan(e.user, e.goal, e.assessment, uuid4())
    reached, release = threading.Event(), threading.Event()
    original = e.provider.generate

    def held(*args, **kwargs):
        reached.set()
        assert release.wait(10)
        return original(*args, **kwargs)

    monkeypatch.setattr(e.provider, "generate", held)
    with ThreadPoolExecutor(max_workers=1) as pool:
        worker = pool.submit(e.ai.work_once, e.user)
        try:
            assert reached.wait(10)
            e.db.execute(
                "update public.profiles set account_status='LOCKED' where id=%s", (e.user,)
            )
            with e.maintenance.transaction(SYSTEM_ACTOR) as c:
                assert (
                    c.execute("select app_private.maintain_ai_jobs(100) as n").fetchone()["n"] >= 1
                )
        finally:
            release.set()
        with pytest.raises(AIError, match="forbidden"):
            worker.result(timeout=10)
    row = e.db.execute(
        "select status,result_ref,usage_data from app_private.ai_runs where id=%s", (job.id,)
    ).fetchone()
    assert (
        row["status"] == "FAILED"
        and row["result_ref"] is None
        and row["usage_data"]["prior_claim_usage_unknown"] is True
    )
    for table in ("ai_runs", "learning_plans", "question_versions", "skill_results"):
        assert not e.db.execute(
            "select has_table_privilege('tn_ai_maintenance',%s,'SELECT') as ok",
            ("app_private." + table,),
        ).fetchone()["ok"]


def test_native_reassessment_starts_after_practice_exposure(learning_native, monkeypatch):
    from learning_fixture import confirmed_plan

    e = learning_native
    plan = confirmed_plan(e)
    e.learning.complete_task(e.user, plan["tasks"][0]["id"], uuid4())
    reached, release = threading.Event(), threading.Event()
    point = {}
    original_audit = e.learning.audit
    original_auth = e.repository.authorize

    def held(c, user, action, result, hashed):
        original_audit(c, user, action, result, hashed)
        if action == "practice.issue":
            point["holder"] = c.info.backend_pid
            reached.set()
            assert release.wait(10)

    def auth(c):
        point["waiter"] = c.info.backend_pid
        return original_auth(c)

    monkeypatch.setattr(e.learning, "audit", held)
    monkeypatch.setattr(e.repository, "authorize", auth)
    with ThreadPoolExecutor(max_workers=2) as pool:
        issue = pool.submit(e.learning.practice.issue, e.user, plan["tasks"][1]["id"], uuid4())
        try:
            assert reached.wait(10)
            reassess = pool.submit(
                e.service.start, e.user, e.goal, uuid4(), "REASSESS", e.assessment
            )
            deadline = time.monotonic() + 5
            while "waiter" not in point and time.monotonic() < deadline:
                threading.Event().wait(0.01)
            wait_for_block(e.db, point["waiter"], point["holder"])
        finally:
            release.set()
        item = issue.result(timeout=10)
        session = reassess.result(timeout=10)
    family = e.db.execute(
        "select e.family_key from app_private.question_exposures e where e.context_id=%s",
        (item["id"],),
    ).fetchone()["family_key"]
    assert not e.db.execute(
        "select 1 from app_private.assessment_candidates where assessment_id=%s and family_key=%s",
        (session.id, family),
    ).fetchone()
    e.service.transition(e.user, session.id, "cancel", uuid4())


def test_native_full_learning_reassessment_adjustment_loop(learning_native):
    from test_learning_service import (
        test_full_backend_loop_adjustment_requires_confirmation_and_preserves_history,
    )

    # Same contract as isolated PGlite, now under actual production transaction/RLS implementation.
    test_full_backend_loop_adjustment_requires_confirmation_and_preserves_history(learning_native)


def test_native_ingestion_expired_lease_cleanup_fences_late_embedding(learning_native, monkeypatch):
    from ai_fixture import source
    from test_worker_ingestion import replace_ingestion_policy

    from app.agents.worker import SYSTEM_ACTOR
    from app.rag.service import RAGError

    e = learning_native
    replace_ingestion_policy(e, lease_seconds=1)
    reached, release = threading.Event(), threading.Event()
    original = e.provider.embed

    def held(*args, **kwargs):
        reached.set()
        assert release.wait(10)
        return original(*args, **kwargs)

    monkeypatch.setattr(e.provider, "embed", held)
    with ThreadPoolExecutor(max_workers=1) as pool:
        worker = pool.submit(source, e)
        try:
            assert reached.wait(10)
            ledger = e.db.execute(
                "select * from app_private.source_ingestion_reservations where "
                "owner_id=%s and status='RUNNING' order by created_at desc limit 1",
                (e.expert,),
            ).fetchone()
            deadline = time.monotonic() + 4
            while time.monotonic() < deadline:
                if e.db.execute(
                    "select clock_timestamp()>%s as expired", (ledger["lease_until"],)
                ).fetchone()["expired"]:
                    break
                threading.Event().wait(0.02)
            with e.maintenance.transaction(SYSTEM_ACTOR) as c:
                assert (
                    c.execute("select app_private.maintain_ingestion(100) as n").fetchone()["n"]
                    >= 1
                )
        finally:
            release.set()
        with pytest.raises(RAGError, match="stale_source_lease"):
            worker.result(timeout=10)
    assert (
        e.db.execute(
            "select status from app_private.source_ingestion_reservations where id=%s",
            (ledger["id"],),
        ).fetchone()["status"]
        == "EXPIRED"
    )
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.source_chunks where source_version_id=%s",
            (ledger["source_id"],),
        )
        == 0
    )


def test_native_ingestion_retry_serializes_cleanup_before_ledger_rows(learning_native, monkeypatch):
    from ai_fixture import source
    from test_worker_ingestion import replace_ingestion_policy

    from app.agents.worker import SYSTEM_ACTOR
    from app.rag import quota

    e = learning_native
    e.operation_config = replace_ingestion_policy(e, lease_seconds=1)
    captured = {}
    ingest, embed = e.rag.ingest, e.provider.embed

    def record(user, body, key):
        captured.update(user=user, body=body, key=key)
        return ingest(user, body, key)

    def crash(*args, **kwargs):
        raise SystemExit("SYNTHETIC process loss")

    monkeypatch.setattr(e.rag, "ingest", record)
    monkeypatch.setattr(e.provider, "embed", crash)
    with pytest.raises(SystemExit):
        source(e, activate=False)
    ledger = e.db.execute(
        "select * from app_private.source_ingestion_reservations where owner_id=%s "
        "and status='RUNNING' order by created_at desc limit 1",
        (e.expert,),
    ).fetchone()
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline:
        if e.db.execute(
            "select clock_timestamp()>%s as expired", (ledger["lease_until"],)
        ).fetchone()["expired"]:
            break
        threading.Event().wait(0.02)
    monkeypatch.setattr(e.provider, "embed", embed)
    # Use a longer new lease after expiry, preserving the old attempt and charge.
    e.operation_config = replace_ingestion_policy(e, lease_seconds=120)
    reached, release = threading.Event(), threading.Event()
    point = {}
    reserve = quota.reserve

    def held(c, *args, **kwargs):
        result = reserve(c, *args, **kwargs)
        point["retry"] = c.info.backend_pid
        reached.set()
        assert release.wait(10)
        return result

    monkeypatch.setattr(quota, "reserve", held)

    def cleanup():
        with e.maintenance.transaction(SYSTEM_ACTOR) as c:
            point["cleanup"] = c.info.backend_pid
            return c.execute("select app_private.maintain_ingestion(100) as n").fetchone()["n"]

    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(ingest, captured["user"], captured["body"], captured["key"])
        try:
            assert reached.wait(10)
            second = pool.submit(cleanup)
            # Cleanup uses a try-lock, not a wait behind the held retry transaction.
            assert second.result(timeout=5) == 0
            assert point["cleanup"] != point["retry"]
        finally:
            release.set()
        assert first.result(timeout=10)["status"] == "READY"
        second.result(timeout=10)
    rows = e.db.execute(
        "select status from app_private.source_ingestion_reservations where source_id=%s "
        "order by created_at",
        (ledger["source_id"],),
    ).fetchall()
    assert [r["status"] for r in rows] == ["EXPIRED", "SUCCEEDED"]
    assert len([call for call in e.provider.calls if call["operation"] == "embed"]) == 2


def test_native_learning_temporal_milestone_preserves_early_measurement(learning_native):
    from test_learning_final_review import (
        test_early_reassessment_never_completes_learning_milestone_or_adjusts,
    )

    test_early_reassessment_never_completes_learning_milestone_or_adjusts(learning_native)


@pytest.mark.parametrize("withdrawal", ["source", "config", "evidence"])
def test_native_stale_plan_recovery_uses_current_evidence(learning_native, withdrawal):
    from test_learning_final_review import (
        test_stale_active_plan_recovery_is_explicit_and_never_carries_progress,
    )

    test_stale_active_plan_recovery_is_explicit_and_never_carries_progress(
        learning_native, withdrawal
    )


def test_native_recovery_confirmation_race_keeps_exact_parent_and_one_active(
    learning_native, monkeypatch
):
    from learning_fixture import confirmed_plan, plan_output
    from test_worker_ingestion import replace_ingestion_policy

    from app.learning.service import LearningError

    e = learning_native
    parent = confirmed_plan(e)
    replace_ingestion_policy(e)
    drafts = []
    for _ in range(2):
        e.provider.outputs = [plan_output(e)]
        job = e.learning.request_replacement(e.user, parent["id"], e.assessment, uuid4())
        assert e.ai.work_once(e.user).status == "SUCCEEDED"
        drafts.append(e.learning.materialize(e.user, job.id, uuid4()))
    first, second = controlled_learning_commands(
        e,
        monkeypatch,
        lambda: e.learning.transition(e.user, drafts[0]["id"], "confirm", uuid4()),
        lambda: e.learning.transition(e.user, drafts[1]["id"], "confirm", uuid4()),
        "learning.confirm",
    )
    assert first["id"] == drafts[0]["id"] and first["status"] == "ACTIVE"
    with pytest.raises(LearningError, match="recovery_parent_unavailable"):
        second.result()
    assert e.learning.get(e.user, parent["id"])["status"] == "SUPERSEDED"
    assert e.learning.get(e.user, drafts[1]["id"])["status"] == "DRAFT"
    assert all(t["carried_from_id"] is None for t in first["tasks"])
    assert (
        e.db.scalar(
            "select count(*) as id from app_private.learning_plans where "
            "goal_id=%s and status='ACTIVE'",
            (e.goal,),
        )
        == 1
    )


# A2 control-plane native regressions. Existing Phase 4-9A assertions remain above unchanged.
@pytest.fixture
def provider_control(native, tmp_path):
    from provider_configuration_fixture import fixture

    native.db.execute(
        "alter role tn_operations_api login;alter role tn_ai_policy_operator_api login"
    )
    operator = NativeCapability(native.db, role="tn_ai_policy_operator")
    f = fixture(
        native.db,
        tmp_path,
        lambda db, role: NativeCapability(db, role=role),
        operator_database=operator,
    )
    try:
        yield f
    finally:
        operator.close()
        f.service.database.close()


def _a2_wait_for_blocked(db, minimum):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        # pg_stat_activity can cache the backend list for this coordinator transaction
        # before fresh pool connections exist. pg_locks reports the live lock queue.
        n = db.execute("""select count(*) as n from pg_locks where locktype='advisory'
            and classid=247 and objid=9 and objsubid=2 and not granted""").fetchone()["n"]
        if n >= minimum:
            return
        time.sleep(0.01)
    pytest.fail("Expected actual PostgreSQL advisory lock wait was not observed")


def _a2_capture(fn):
    try:
        return ("ok", fn())
    except Exception as e:
        return ("error", e)


def test_a2_native_same_receipt_two_connections(provider_control):
    f = provider_control
    key = uuid4()
    db = f.db
    db.execute("begin")
    db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(f.service.mutate, f.admin, "CREATE_PROVIDER", key, f.draft)
        b = pool.submit(f.service.mutate, f.admin, "CREATE_PROVIDER", key, f.draft)
        try:
            _a2_wait_for_blocked(db, 2)
        finally:
            db.execute("commit")
        assert a.result(15) == b.result(15)
    assert (
        db.execute(
            "select count(*) as n from app_private.ai_provider_versions where created_by=%s",
            (f.admin,),
        ).fetchone()["n"]
        == 1
    )
    assert len(f.service.database.pids) >= 2


def test_a2_native_operator_cas_one_winner(provider_control):
    f = provider_control
    db = f.db
    signed = f.signed({**f.security, "id": str(uuid4()), "version": 2})
    epoch = f.epoch()
    db.execute("begin")
    db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(
            _a2_capture, lambda: f.operator.run("REGISTER_SECURITY", epoch, uuid4(), signed)
        )
        b = pool.submit(
            _a2_capture, lambda: f.operator.run("REGISTER_SECURITY", epoch, uuid4(), signed)
        )
        try:
            _a2_wait_for_blocked(db, 2)
        finally:
            db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sorted(r[0] for r in results) == ["error", "ok"]
    assert (
        getattr(results[0 if results[0][0] == "error" else 1][1].__cause__, "sqlstate", None)
        == "23505"
    )


def test_a2_native_budget_claim_one_reservation(provider_control):
    from uuid import UUID

    from provider_configuration_fixture import allow_probe

    from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest

    f = provider_control
    db = f.db
    result = f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), f.draft)
    pid = UUID(result["id"])
    budget, permit = allow_probe(f, pid, units=1, concurrent=1)
    body = ProbeRequest(
        budget_policy_id=UUID(budget["id"]),
        permit_id=permit,
        reservation_units=1,
        deadline_seconds=10,
        reason="Synthetic",
    )
    db.execute("begin")
    db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(
            _a2_capture,
            lambda: f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), body, identity=pid),
        )
        b = pool.submit(
            _a2_capture,
            lambda: f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), body, identity=pid),
        )
        try:
            _a2_wait_for_blocked(db, 2)
        finally:
            db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sorted(r[0] for r in results) == ["error", "ok"]
    error = next(r[1] for r in results if r[0] == "error")
    assert error.code == "admin_test_quota_exceeded"
    assert (
        db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where actor_id=%s", (f.admin,)
        ).fetchone()["n"]
        == 1
    )


@pytest.mark.parametrize("withdraw_first", [True, False])
def test_a2_native_retirement_vs_admission_both_orders(provider_control, withdraw_first):
    from uuid import UUID

    from provider_configuration_fixture import allow_probe

    from app.agents.provider_configuration.contracts import ImpactMutation
    from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest

    f = provider_control
    db = f.db
    result = f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), f.draft)
    pid = UUID(result["id"])
    budget, permit = allow_probe(f, pid)
    body = ProbeRequest(
        budget_policy_id=UUID(budget["id"]),
        permit_id=permit,
        reservation_units=1,
        deadline_seconds=10,
        reason="Synthetic",
    )
    preview = f.service.impact(f.admin, "RETIRE", pid)
    retire_body = ImpactMutation(
        confirmation_token=preview["confirmation_token"], acknowledged_maximum=0, reason="Synthetic"
    )
    original = f.service.database
    committed = threading.Event()
    release = threading.Event()

    class Hold:
        @contextmanager
        def transaction(self, user, *, read_only=False):
            with original.transaction(user, read_only=read_only) as c:
                yield c
                if threading.current_thread().name.startswith("a2-winner"):
                    committed.set()
                    assert release.wait(10)

    f.service.database = Hold()

    def retire():
        return f.service.mutate(
            f.admin, "RETIRE_PROVIDER", uuid4(), retire_body, identity=pid, if_match=preview["etag"]
        )

    def queue():
        return f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), body, identity=pid)

    first, second = (retire, queue) if withdraw_first else (queue, retire)
    try:
        with (
            ThreadPoolExecutor(max_workers=1, thread_name_prefix="a2-winner") as one,
            ThreadPoolExecutor(max_workers=1) as two,
        ):
            a = one.submit(_a2_capture, first)
            assert committed.wait(10)
            b = two.submit(_a2_capture, second)
            try:
                _a2_wait_for_blocked(db, 1)
            finally:
                release.set()
            assert a.result(15)[0] == "ok"
            outcome = b.result(15)
            if withdraw_first:
                assert outcome[0] == "error" and outcome[1].code == "configuration_not_eligible"
            else:
                # Admission changed the impact preview. Retirement must ask for reconfirmation.
                assert outcome[0] == "error" and outcome[1].code == "impact_changed"
    finally:
        f.service.database = original
        release.set()


def test_a2_native_consistent_read_snapshot(provider_control):
    from uuid import UUID

    f = provider_control
    result = f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), f.draft)
    pid = UUID(result["id"])
    with f.service.transaction(f.admin) as c:
        before = f.service.epochs(c)
        assert f.service.provider(c, pid)["state"] == "DRAFT"
        preview = f.service.impact(f.admin, "RETIRE", pid)
        from app.agents.provider_configuration.contracts import ImpactMutation

        with ThreadPoolExecutor(max_workers=1) as pool:
            pool.submit(
                f.service.mutate,
                f.admin,
                "RETIRE_PROVIDER",
                uuid4(),
                ImpactMutation(
                    confirmation_token=preview["confirmation_token"],
                    acknowledged_maximum=0,
                    reason="Synthetic",
                ),
                identity=pid,
                if_match=preview["etag"],
            ).result(15)
        assert f.service.provider(c, pid)["state"] == "DRAFT" and f.service.epochs(c) == before
    assert f.service.read(f.admin, "provider", pid)["provider"]["state"] == "RETIRED"


# F01-F04 follow-up: isolated PostgreSQL connections, no live providers.
def _review_budget_wait(db):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        locks = db.execute("""select objid,count(distinct pid) as n from pg_locks where
            locktype='advisory' and classid=247 and objsubid=2 and not granted
            and objid in (9,10) group by objid""").fetchall()
        seen = {row["objid"]: row["n"] for row in locks}
        if seen.get(9, 0) >= 1 and seen.get(10, 0) >= 1:
            return
        time.sleep(0.01)
    pytest.fail("Expected one request waiting on quota and another on policy fence")


@pytest.mark.parametrize("limit_kind", ["calls", "units"])
def test_a2_review_native_cumulative_permit_across_policy_versions(provider_control, limit_kind):
    from uuid import UUID

    from provider_configuration_fixture import allow_probe
    from provider_review_fixture import create, replace_budget, request

    f = provider_control
    db = f.db
    pid = UUID(create(f)["id"])
    other_actor = f.admin
    if limit_kind == "calls":
        from psycopg.types.json import Jsonb

        other_actor = uuid4()
        db.execute(
            "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
            (other_actor, Jsonb({"name": "SYNTHETIC PERMIT ACTOR"})),
        )
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'admin')",
            (other_actor,),
        )
        kwargs = {
            "max_calls": 1,
            "permit_overrides": {
                "actor_scope": {
                    "kind": "ADMIN_ALLOWLIST_V1",
                    "actor_ids": sorted([str(f.admin), str(other_actor)]),
                }
            },
        }
    else:
        kwargs = {"permit_overrides": {"max_units": 1}}
    budget, permit = allow_probe(f, pid, units=1000, concurrent=10, **kwargs)
    updated = replace_budget(f, budget)
    db.execute("begin")
    db.execute("select pg_advisory_xact_lock(247,10)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(
            _a2_capture,
            lambda: f.service.mutate(
                f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid
            ),
        )
        b = pool.submit(
            _a2_capture,
            lambda: f.service.mutate(
                other_actor, "QUEUE_TEST", uuid4(), request(updated, permit), identity=pid
            ),
        )
        try:
            _review_budget_wait(db)
        finally:
            db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sorted(r[0] for r in results) == ["error", "ok"]
    assert next(r[1] for r in results if r[0] == "error").code == "admin_test_quota_exceeded"
    row = db.execute(
        "select count(*) as n,sum(reserved_units) as units,sum(provider_calls) as calls "
        "from app_private.ai_admin_jobs where permit_id=%s",
        (permit,),
    ).fetchone()
    assert row["n"] == 1 and row["units"] == 1 and row["calls"] == 0
    assert len(f.service.database.pids) >= 2


def test_a2_review_native_direct_sql_permit_cannot_double_reserve(provider_control):
    from uuid import UUID

    from provider_configuration_fixture import allow_probe
    from provider_review_fixture import create, queue_payload, sql_queue

    f = provider_control
    db = f.db
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid, max_calls=1, concurrent=10)
    first = queue_payload(f, pid, budget, permit)
    second = queue_payload(f, pid, budget, permit)
    db.execute("begin")
    db.execute("select pg_advisory_xact_lock(247,10)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(_a2_capture, lambda: sql_queue(f, first))
        b = pool.submit(_a2_capture, lambda: sql_queue(f, second))
        try:
            _review_budget_wait(db)
        finally:
            db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sorted(r[0] for r in results) == ["error", "ok"]
    assert next(r[1] for r in results if r[0] == "error").code == "admin_test_quota_exceeded"
    assert (
        db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where permit_id=%s", (permit,)
        ).fetchone()["n"]
        == 1
    )


@pytest.mark.parametrize(
    "target", ["pinned_security", "current_security", "pinned_budget", "current_budget", "permit"]
)
def test_a2_review_native_deadline_coverage(provider_control, target, monkeypatch):
    from test_provider_review import test_exact_deadline_boundary_service_and_database as check

    check(provider_control, target, monkeypatch)


@pytest.mark.parametrize("withdraw_first", [True, False])
def test_a2_review_native_rollback_credential_revocation_order(provider_control, withdraw_first):
    from provider_review_fixture import draft_config, historical_provider, rollback

    f = provider_control
    db = f.db
    pid, cid = historical_provider(f)
    source = draft_config(f, pid)
    initial = db.execute("select count(*) as n from app_private.operation_configs").fetchone()["n"]
    if withdraw_first:
        db.execute("begin")
        db.execute("select pg_advisory_xact_lock(247,9)")
        db.execute(
            "update app_private.ai_provider_credentials set state='REVOKED' where id=%s", (cid,)
        )
        with ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(_a2_capture, lambda: rollback(f, source))
            # The preview itself is READ ONLY; mutation then waits behind withdrawal.
            try:
                _a2_wait_for_blocked(db, 1)
            finally:
                db.execute("commit")
            outcome = future.result(15)
        assert outcome[0] == "error"
        assert (
            db.execute("select count(*) as n from app_private.operation_configs").fetchone()["n"]
            == initial
        )
    else:
        original = f.service.database
        at_commit = threading.Event()
        release = threading.Event()

        class Hold:
            @contextmanager
            def transaction(self, user, *, read_only=False):
                with original.transaction(user, read_only=read_only) as c:
                    yield c
                    if not read_only:
                        at_commit.set()
                        assert release.wait(10)

        f.service.database = Hold()

        def withdraw():
            connection = NativeBridge(db.dsn)
            try:
                connection.execute("begin")
                connection.execute("select pg_advisory_xact_lock(247,9)")
                connection.execute(
                    "update app_private.ai_provider_credentials set state='REVOKED' where id=%s",
                    (cid,),
                )
                connection.execute("commit")
            finally:
                connection.close()

        try:
            with ThreadPoolExecutor(max_workers=2) as pool:
                one = pool.submit(rollback, f, source)
                assert at_commit.wait(10)
                two = pool.submit(withdraw)
                try:
                    _a2_wait_for_blocked(db, 1)
                finally:
                    release.set()
                result = one.result(15)
                two.result(15)
            assert result["source_config_id"] == str(source) and result["id"] != str(source)
            assert (
                db.execute("select count(*) as n from app_private.operation_configs").fetchone()[
                    "n"
                ]
                == initial + 1
            )
        finally:
            f.service.database = original
            release.set()
        from app.agents.provider_configuration.crypto import ControlError

        with pytest.raises(ControlError):
            rollback(f, source)
    assert (
        db.execute(
            "select state from app_private.ai_provider_credentials where id=%s", (cid,)
        ).fetchone()["state"]
        == "REVOKED"
    )


# A3 native interleavings: dedicated worker login, isolated pg17, synthetic ports only.
@pytest.fixture
def provider_runtime_native(provider_control):
    from provider_runtime_fixture import worker

    f = provider_control
    f.db.execute("alter role tn_provider_admin_worker_api login")
    pools = []

    def make(factory=None):
        def database(db, role):
            pool = NativeCapability(db, role=role)
            pools.append(pool)
            return pool

        return worker(f, database, factory=factory)

    try:
        yield f, make
    finally:
        for pool in pools:
            pool.close()


def _a3_wait_for_quota(db, count):
    end = time.monotonic() + 10
    while time.monotonic() < end:
        n = db.execute("""select count(*) as n from pg_locks where locktype='advisory'
            and classid=247 and objid=10 and objsubid=2 and not granted""").fetchone()["n"]
        if n >= count:
            return
        time.sleep(0.01)
    pytest.fail("Controlled quota interleaving was not observed")


def test_a3_native_duplicate_claim_is_exclusive(provider_runtime_native):
    from provider_runtime_fixture import queued

    f, make = provider_runtime_native
    queued(f)
    w, _ = make()
    f.db.execute("begin")
    f.db.execute("select pg_advisory_xact_lock(247,10)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a, b = pool.submit(w.claim, f.admin), pool.submit(w.claim, f.admin)
        try:
            _a3_wait_for_quota(f.db, 2)
        finally:
            f.db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sum(r is not None for r in results) == 1
    assert next(r for r in results if r is not None)["attempt_count"] == 1
    assert len(w.db.pids) >= 2


@pytest.mark.parametrize("wider_security", [False, True])
def test_a3_native_shared_outbound_limit_blocks_second_authorization(
    provider_runtime_native, wider_security
):
    from provider_review_fixture import request
    from provider_runtime_fixture import queued

    f, make = provider_runtime_native
    if wider_security:
        policy = {
            **f.security,
            "id": str(uuid4()),
            "version": 2,
            "limits": {**f.security["limits"], "max_concurrency": 4},
        }
        signed = f.signed(policy)
        f.command("REGISTER_SECURITY", signed)
        f.command("HEAD_SECURITY", {"id": policy["id"]})
        f.body["security_policy_ref"] = {
            "id": policy["id"],
            "version": 2,
            "sha256": signed["sha256"],
            "environment": f.environment,
        }
    pid, budget, permit, _ = queued(f, concurrent=10)
    f.service.mutate(
        f.admin, "QUEUE_TEST", uuid4(), request(budget, permit, seconds=30), identity=pid
    )
    w, _ = make()
    first, second = w.claim(f.admin), w.claim(f.admin)
    assert first["id"] != second["id"]
    f.db.execute("begin")
    f.db.execute("select pg_advisory_xact_lock(247,10)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(_a2_capture, lambda: w.authorize(f.admin, first))
        b = pool.submit(_a2_capture, lambda: w.authorize(f.admin, second))
        try:
            _a3_wait_for_quota(f.db, 2)
        finally:
            f.db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sorted(r[0] for r in results) == ["error", "ok"]
    assert next(r[1] for r in results if r[0] == "error").code == "provider_busy"
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where environment=%s",
            (f.environment,),
        ).fetchone()["n"]
        == 1
    )
    assert (
        f.db.execute(
            "select sum(provider_calls) as n from app_private.ai_admin_jobs where environment=%s",
            (f.environment,),
        ).fetchone()["n"]
        == 1
    )


@pytest.mark.parametrize("target", ["provider", "credential", "security"])
def test_a3_native_withdrawal_during_request_holds_no_database_lock(
    provider_runtime_native, target
):
    from provider_runtime_fixture import SyntheticFactory, queued

    f, make = provider_runtime_native
    pid, _, _, identity = queued(f)
    at_http, release = threading.Event(), threading.Event()

    def http():
        at_http.set()
        assert release.wait(10)

    w, factory = make(SyntheticFactory(hook=http))
    with ThreadPoolExecutor(max_workers=1) as pool:
        result = pool.submit(w.work_once, f.admin)
        assert at_http.wait(10)
        try:
            f.db.execute("begin")
            f.db.execute("set local statement_timeout='3s'")
            f.db.execute("select pg_advisory_xact_lock(247,9)")
            if target == "provider":
                f.db.execute(
                    "update app_private.ai_provider_versions set state='RETIRED' where id=%s",
                    (pid,),
                )
            elif target == "credential":
                f.db.execute(
                    "update app_private.ai_provider_credentials set state='REVOKED' "
                    "where id=(select credential_id from app_private.ai_provider_versions "
                    "where id=%s)",
                    (pid,),
                )
            else:
                f.db.execute(
                    "update app_private.ai_security_policies set state='REVOKED' where id=%s",
                    (f.security["id"],),
                )
            f.db.execute("commit")
        finally:
            release.set()
        done = result.result(15)
    assert len(factory.calls) == 1 and done["status"] == "FAILED"
    assert done["result_code"] in ("provider_unavailable", "policy_revoked")
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["provider_calls"] == 1 and row["usage_known"]
    assert f.service.read(f.admin, "provider", pid)["provider"]["state"] != "VERIFIED"


def test_a3_native_withdrawal_before_claim_makes_zero_calls(provider_runtime_native):
    from provider_runtime_fixture import queued

    f, make = provider_runtime_native
    pid, _, _, identity = queued(f)
    w, factory = make()
    f.db.execute("begin")
    f.db.execute("select pg_advisory_xact_lock(247,9)")
    f.db.execute("update app_private.ai_provider_versions set state='RETIRED' where id=%s", (pid,))
    with ThreadPoolExecutor(max_workers=1) as pool:
        future = pool.submit(w.work_once, f.admin)
        try:
            _a2_wait_for_blocked(f.db, 1)
        finally:
            f.db.execute("commit")
        assert future.result(15) is None
    assert factory.calls == []
    assert (
        f.db.execute(
            "select provider_calls from app_private.ai_admin_jobs where id=%s", (identity,)
        ).fetchone()["provider_calls"]
        == 0
    )


def test_a3_native_authorization_audit_failure_rolls_back_call_and_budget(provider_runtime_native):
    from provider_runtime_fixture import queued

    from app.agents.provider_configuration.crypto import ControlError

    f, make = provider_runtime_native
    _, _, _, identity = queued(f)
    w, factory = make()
    claimed = w.claim(f.admin)
    f.db.execute("""create function public.a3_fail_audit() returns trigger language plpgsql as $$
        begin if new.action='provider.authorize' then
            raise exception 'Synthetic audit failure';
        end if;return new;end $$;
        create trigger a3_fail_audit before insert on app_private.audit_events
            for each row execute function public.a3_fail_audit();""")
    try:
        with pytest.raises(ControlError, match="provider_worker_unavailable"):
            w.authorize(f.admin, claimed)
        assert (
            f.db.execute(
                "select provider_calls from app_private.ai_admin_jobs where id=%s", (identity,)
            ).fetchone()["provider_calls"]
            == 0
        )
        assert (
            f.db.execute(
                "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
                (identity,),
            ).fetchone()["n"]
            == 0
        )
        assert factory.calls == []
    finally:
        f.db.execute(
            "drop trigger a3_fail_audit on app_private.audit_events;"
            "drop function public.a3_fail_audit()"
        )


def test_a3_native_terminal_probe_finalization_is_once_only(provider_runtime_native):
    from provider_runtime_fixture import queued

    from app.agents.provider_runtime.worker import PROBE_INPUT

    f, make = provider_runtime_native
    _, _, _, identity = queued(f)
    w, factory = make()
    claimed = w.claim(f.admin)
    resolved = w.authorize(f.admin, claimed)
    observation = factory.create(resolved).generate(
        PROBE_INPUT, kind="PLAN", budget=resolved.budget
    )
    result = {
        "outcome": "synthetic_contract_only",
        "evidence_class": "SYNTHETIC_CONTRACT",
        "contract": "iterprep-provider-probe-v1:" + claimed["probe_kind"],
        "schema_sha256": claimed["probe_schema_sha256"],
        "usage": observation.usage,
        "request_id": observation.request_id,
    }
    f.db.execute("begin")
    f.db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(
            _a2_capture, lambda: w.finish(f.admin, claimed, result, call_id=resolved.call_id)
        )
        b = pool.submit(
            _a2_capture, lambda: w.finish(f.admin, claimed, result, call_id=resolved.call_id)
        )
        try:
            _a2_wait_for_blocked(f.db, 2)
        finally:
            f.db.execute("commit")
        outcomes = [a.result(15), b.result(15)]
    assert sorted(v[0] for v in outcomes) == ["error", "ok"]
    assert next(v[1] for v in outcomes if v[0] == "error").code == "stale_provider_lease"
    assert len(factory.calls) == 1
    assert (
        f.db.execute(
            "select count(*) as n from app_private.audit_events "
            "where action='provider.finish' and entity_id=%s",
            (identity,),
        ).fetchone()["n"]
        == 1
    )
    assert (
        f.db.execute(
            "select status from app_private.ai_runtime_calls where admin_job_id=%s", (identity,)
        ).fetchone()["status"]
        == "FINISHED"
    )


# A4 controlled interleavings; isolated synthetic corpus and no activation bypass.
@pytest.fixture
def provider_index_native(provider_control):
    from rag_index_fixture import fixture

    f = provider_control
    f.db.execute("alter role tn_provider_admin_worker_api login")
    pools = []

    def database(db, role):
        pool = NativeCapability(db, role=role)
        pools.append(pool)
        return pool

    try:
        yield fixture(f, database)
    finally:
        for pool in pools:
            pool.close()


def test_a4_native_duplicate_claim_is_exclusive(provider_index_native):
    from rag_index_fixture import create

    e = provider_index_native
    create(e)
    e.db.execute("begin")
    e.db.execute("select pg_advisory_xact_lock(247,10)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(e.worker.claim, e.f.admin)
        b = pool.submit(e.worker.claim, e.f.admin)
        try:
            _a3_wait_for_quota(e.db, 2)
        finally:
            e.db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sum(r is not None for r in results) == 1
    assert len(e.worker.service.db.pids) >= 2
    assert e.factory.calls == []


@pytest.mark.parametrize("withdraw_first", [True, False])
def test_a4_native_source_withdrawal_authorization_and_finalization(
    provider_index_native, withdraw_first
):
    from rag_index_fixture import create

    e = provider_index_native
    job, _ = create(e)
    if withdraw_first:
        e.db.execute("begin")
        e.db.execute("select pg_advisory_xact_lock(247,8)")
        e.db.execute(
            "update app_private.source_versions set status='RETIRED' where id=%s", (e.sid,)
        )
        with ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(e.worker.work_once, e.f.admin)
            try:
                end = time.monotonic() + 10
                while time.monotonic() < end:
                    if e.db.execute(
                        "select count(*) as n from pg_locks where locktype='advisory' "
                        "and classid=247 and objid=8 and not granted"
                    ).fetchone()["n"]:
                        break
                    time.sleep(0.01)
                else:
                    pytest.fail("Expected controlled source fence wait")
            finally:
                e.db.execute("commit")
            assert future.result(15) is None
        assert e.factory.calls == []
    else:
        entered, release = threading.Event(), threading.Event()

        def http():
            entered.set()
            assert release.wait(10)

        e.factory.hook = http
        with ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(e.worker.work_once, e.f.admin)
            assert entered.wait(10)
            try:
                e.db.execute("begin")
                e.db.execute("set local statement_timeout='3s'")
                e.db.execute("select pg_advisory_xact_lock(247,8)")
                e.db.execute(
                    "update app_private.source_versions set status='RETIRED' where id=%s", (e.sid,)
                )
                e.db.execute("commit")
            finally:
                release.set()
            assert future.result(15)["status"] == "FAILED"
        assert len(e.factory.calls) == 1
    assert (
        e.db.execute(
            "select count(*) as n from app_private.rag_chunk_embeddings where index_id=%s",
            (job["index_id"],),
        ).fetchone()["n"]
        == 0
    )


def test_a4_native_quota_admission_serializes_two_jobs(provider_index_native):
    from uuid import uuid4

    from provider_review_fixture import replace_budget

    e = provider_index_native
    preview = e.service.preview(e.f.admin, e.scope)
    import json

    from app.rag.indexes.contracts import BuildRequest

    body = BuildRequest.model_validate_json(
        json.dumps(
            e.scope.model_dump(mode="json") | {"expected_corpus_sha256": preview["corpus_sha256"]}
        )
    )
    replace_budget(e.f, e.budget, global_units=1, subject_units=1, max_reservation_units=1)
    e.db.execute("begin")
    e.db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(_a2_capture, lambda: e.service.create(e.f.admin, body, uuid4()))
        b = pool.submit(_a2_capture, lambda: e.service.create(e.f.admin, body, uuid4()))
        try:
            _a2_wait_for_blocked(e.db, 2)
        finally:
            e.db.execute("commit")
        results = [a.result(15), b.result(15)]
    assert sorted(x[0] for x in results) == ["error", "ok"]
    assert next(x[1] for x in results if x[0] == "error").code == "index_quota_exceeded"
    assert (
        e.db.execute(
            "select count(*) as n from app_private.ai_admin_jobs "
            "where kind='REINDEX' and environment=%s",
            (e.f.environment,),
        ).fetchone()["n"]
        == 1
    )


def test_a4_native_audit_failure_rolls_back_batch_authorization(provider_index_native):
    from rag_index_fixture import create

    from app.agents.provider_configuration.crypto import ControlError

    e = provider_index_native
    job, _ = create(e)
    claim = e.worker.claim(e.f.admin)
    e.db.execute("""create function public.a4_fail_audit() returns trigger language plpgsql as $$
        begin if new.action='rag.authorize' then raise exception 'SYNTHETIC audit failure';
        end if;return new;end $$;
        create trigger a4_fail_audit before insert on app_private.audit_events
        for each row execute function public.a4_fail_audit();""")
    try:
        with pytest.raises(ControlError, match="index_database_unavailable"):
            with e.worker.service.transaction(e.f.admin) as c:
                e.worker.command(
                    c,
                    "AUTHORIZE",
                    e.worker.identity(claim)
                    | {"ordinal": 0, "evidence_class": "SYNTHETIC_CONTRACT"},
                )
        assert (
            e.db.execute(
                "select provider_calls from app_private.ai_admin_jobs where id=%s", (job["id"],)
            ).fetchone()["provider_calls"]
            == 0
        )
        assert (
            e.db.execute(
                "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
                (job["id"],),
            ).fetchone()["n"]
            == 0
        )
        assert e.factory.calls == []
    finally:
        e.db.execute(
            "drop trigger a4_fail_audit on app_private.audit_events;"
            "drop function public.a4_fail_audit()"
        )


def test_a4_native_upload_readiness_fences_claim_without_locks_over_storage(provider_index_native):
    from test_rag_index_review import ConditionalS3, storage, upload_case

    from app.agents.provider_configuration.crypto import ControlError
    from app.rag.indexes.service import IndexService
    from app.rag.indexes.worker import IndexWorker

    e = provider_index_native
    _, source, build = upload_case(e)
    e.db.execute("alter role tn_rag_api login")
    db = NativeCapability(e.db, role="tn_rag")
    svc = IndexService(db, e.f.environment)
    entered, release = threading.Event(), threading.Event()

    def upload():
        entered.set()
        assert release.wait(10)

    st = storage(ConditionalS3(hook=upload))
    try:
        with ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(svc.ingest, e.f.admin, source, build, uuid4(), st)
            assert entered.wait(10)
            try:
                # Real second connection can acquire BOTH withdrawal fences while
                # storage is blocked: no DB transaction/lock spans external I/O.
                e.db.execute("begin")
                e.db.execute("set local statement_timeout='3s'")
                e.db.execute("select pg_advisory_xact_lock(247,9)")
                e.db.execute("select pg_advisory_xact_lock(247,8)")
                e.db.execute("commit")
                assert e.worker.claim(e.f.admin) is None
                assert e.f.admin not in e.worker.owners()
                row = e.db.execute(
                    "select id,upload_verified_at from app_private.ai_admin_jobs "
                    "where kind='REINDEX' and environment=%s",
                    (e.f.environment,),
                ).fetchone()
                assert row["upload_verified_at"] is None and e.factory.calls == []
                with pytest.raises(ControlError, match="stale_index_lease"):
                    with e.worker.service.transaction(e.f.admin) as c:
                        e.worker.command(
                            c,
                            "READ_BATCH",
                            {"id": str(row["id"]), "lease_token": str(uuid4()), "ordinal": 0},
                        )
            finally:
                if e.db.connection.info.transaction_status != psycopg.pq.TransactionStatus.IDLE:
                    e.db.execute("rollback")
                release.set()
            job = future.result(15)
        assert svc.ingestion_command(e.f.admin, "STATE", job["id"])["upload_verified"]
        worker = IndexWorker(e.worker.service.db, e.resolver, e.f.environment, storage=st)
        assert worker.work_once(e.f.admin)["status"] == "SUCCEEDED"
        assert len(e.factory.calls) > 0 and len(db.pids) >= 1
    finally:
        release.set()
        db.close()


@pytest.mark.parametrize("role", ["tn_agents", "tn_learning"])
def test_a4_native_historical_reader_uses_restricted_login_and_read_only_tx(provider_control, role):
    from app.agents.service import AIError, AIService

    f = provider_control
    f.db.execute("alter role tn_learning_api login;alter role tn_agents_api login")
    # The reader needs the current learner role, not Admin permission.
    f.db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='admin'", (f.admin,)
    )
    before = f.db.execute(
        "select (select count(*) from app_private.ai_runtime_calls) as calls, "
        "(select count(*) from app_private.ai_admin_jobs) as jobs, "
        "(select count(*) from app_private.audit_events) as audit"
    ).fetchone()
    db = NativeCapability(f.db, role=role)
    try:
        with db.transaction(f.admin, read_only=True) as c:
            assert (
                c.execute("show transaction_read_only").fetchone()["transaction_read_only"] == "on"
            )
            identity = c.execute("select current_user as role,session_user as login").fetchone()
            assert identity == {"role": role, "login": role + "_api"}
            assert c.execute(
                "select app_private.rag_history_config(%s) as result", (uuid4(),)
            ).fetchone()["result"] == {"unavailable": True}
            with pytest.raises(AIError, match="managed_provenance_unavailable"):
                AIService.managed_scope(c, uuid4(), historical=True)
            assert c.execute("select 1 as ok").fetchone()["ok"] == 1
        assert (
            f.db.execute(
                "select (select count(*) from app_private.ai_runtime_calls) as calls, "
                "(select count(*) from app_private.ai_admin_jobs) as jobs, "
                "(select count(*) from app_private.audit_events) as audit"
            ).fetchone()
            == before
        )
    finally:
        db.close()


def test_a4_native_learning_historical_reader_cannot_execute_runtime_or_access_secrets(
    provider_control,
):
    from psycopg.types.json import Jsonb

    f = provider_control
    f.db.execute("alter role tn_learning_api login")
    db = NativeCapability(f.db, role="tn_learning")
    identity, payload = uuid4(), Jsonb({"id": str(uuid4())})
    denied = (
        [
            ("select app_private.rag_ai(%s,%s)", (command, payload))
            for command in (
                "CONFIG",
                "HISTORY_CONFIG",
                "AUTHORIZE",
                "INSPECT",
                "SETTLE",
                "SETTLE_FAILED",
            )
        ]
        + [
            ("select app_private.rag_policy(%s,%s)", (kind, identity))
            for kind in ("SECURITY", "BUDGET")
        ]
        + [
            ("select app_private.rag_config(%s,true)", (identity,)),
            ("select ciphertext from app_private.ai_provider_credentials", ()),
            ("select * from app_private.ai_runtime_calls", ()),
            ("update app_private.ai_runtime_calls set status='UNKNOWN' where false", ()),
            ("delete from app_private.ai_runtime_calls where false", ()),
        ]
    )
    try:
        for sql, args in denied:
            with pytest.raises(DatabaseUnavailable) as error:
                with db.transaction(f.admin) as c:
                    c.execute(sql, args)
            assert error.value.__cause__.sqlstate == "42501", sql
    finally:
        db.close()


@pytest.mark.parametrize("withdrawal", ["locked", "learner_revoked", "no_identity"])
def test_a4_native_historical_reader_requires_current_learner_authority(
    provider_control, withdrawal
):
    f = provider_control
    f.db.execute("alter role tn_learning_api login")
    if withdrawal == "locked":
        f.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (f.admin,))
    elif withdrawal == "learner_revoked":
        f.db.execute(
            "delete from app_private.user_roles where user_id=%s and role_code='learner'",
            (f.admin,),
        )
    db = NativeCapability(f.db, role="tn_learning")
    try:
        with pytest.raises(DatabaseUnavailable) as error:
            with db.transaction(
                None if withdrawal == "no_identity" else f.admin, read_only=True
            ) as c:
                c.execute("select app_private.rag_history_config(%s)", (uuid4(),))
        assert error.value.__cause__.sqlstate == "42501"
    finally:
        db.close()


def test_a4_native_historical_read_grant_does_not_bypass_a6_activation(provider_index_native):
    from psycopg.types.json import Jsonb

    e = provider_index_native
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
            "insert into app_private.operation_configs(version,status,settings,created_by,"
            "ai_environment,"
            "ai_generation_provider_id,ai_embedding_provider_id,ai_execution_budget_id) "
            "values(%s,'ACTIVE',%s,%s,%s,%s,%s,%s)",
            (version, Jsonb(settings), e.f.admin, e.f.environment, e.pid, e.pid, e.budget["id"]),
        )
    assert not e.db.execute(
        "select id from app_private.operation_configs where ai_environment=%s and status='ACTIVE'",
        (e.f.environment,),
    ).fetchone()
    assert e.factory.calls == []


@pytest.fixture
def activation_native(provider_control):
    from provider_activation_fixture import setup

    f = provider_control
    f.db.execute("alter role tn_provider_admin_worker_api login;alter role tn_agents_api login")
    databases = []

    def make(db, role):
        result = NativeCapability(db, role=role)
        databases.append(result)
        return result

    try:
        yield setup(f, make)
    finally:
        for database in databases:
            database.close()


def test_a61_native_legitimate_test_activation_and_role_boundaries(activation_native):
    from provider_activation_fixture import activate, draft

    from app.agents.service import AIError, AIService

    e = activation_native
    cfg = draft(e)
    assert activate(e, cfg)["status"] == "ACTIVE"
    ai = AIService(
        e.database_factory(e.db, "tn_agents"), None, resolver=cfg.resolver, allow_test=True
    )
    with ai.db.transaction(e.f.admin, read_only=True) as c:
        row, policy = ai.policy(c)
    assert str(row["id"]) == str(cfg.id) and policy.purpose == "TEST"
    ai.allow_test = False
    with pytest.raises(AIError, match="test_configuration"):
        with ai.db.transaction(e.f.admin, read_only=True) as c:
            ai.policy(c)
    for role in ("tn_learning", "tn_agents", "tn_provider_admin_worker"):
        assert not e.db.execute(
            (
                "select "
                "has_function_privilege(%s,'app_private.ai_activate_operation(jso"
                "nb)','EXECUTE') as ok"
            ),
            (role,),
        ).fetchone()["ok"]
        assert not e.db.execute(
            "select has_table_privilege(%s,'app_private.ai_provider_verifications','INSERT') as ok",
            (role,),
        ).fetchone()["ok"]
    assert (
        e.db.execute(
            (
                "select count(*) as n from app_private.ai_admin_jobs where "
                "environment=%s and kind='PROVIDER_TEST' and status='SUCCEEDED'"
            ),
            (e.f.environment,),
        ).fetchone()["n"]
        == 0
    )


def test_a61_native_controlled_concurrent_activation_one_winner(activation_native):
    from provider_activation_fixture import activate, draft

    e = activation_native
    cfg = draft(e)
    preview = e.f.service.impact(e.f.admin, "ACTIVATE", cfg.id)
    e.db.execute("begin")
    e.db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        try:
            a = pool.submit(_a2_capture, lambda: activate(e, cfg, uuid4(), preview))
            _a2_wait_for_blocked(e.db, 1)
            b = pool.submit(_a2_capture, lambda: activate(e, cfg, uuid4(), preview))
            _a2_wait_for_blocked(e.db, 2)
        finally:
            e.db.execute("commit")
        outcomes = [a.result(timeout=30), b.result(timeout=30)]
    assert sum(status == "ok" for status, _ in outcomes) == 1
    assert [error.code for status, error in outcomes if status == "error"] == ["impact_changed"]
    assert (
        e.db.execute(
            "select count(*) as n from app_private.operation_configs where status='ACTIVE'"
        ).fetchone()["n"]
        == 1
    )
    assert (
        e.db.execute(
            (
                "select count(*) as n from app_private.audit_events where "
                "action='operation.activated' and entity_id=%s"
            ),
            (cfg.id,),
        ).fetchone()["n"]
        == 1
    )


@pytest.mark.parametrize("withdraw_first", [True, False])
def test_a61_native_activation_withdrawal_order(activation_native, withdraw_first):
    from provider_activation_fixture import activate, draft

    e = activation_native
    cfg = draft(e)
    preview = e.f.service.impact(e.f.admin, "ACTIVATE", cfg.id)

    def do_activate():
        return activate(e, cfg, uuid4(), preview)

    def do_withdraw():
        return e.f.command("REVOKE_SECURITY", {"id": e.security["id"]})

    first, second = (do_withdraw, do_activate) if withdraw_first else (do_activate, do_withdraw)
    e.db.execute("begin")
    e.db.execute("select pg_advisory_xact_lock(247,9)")
    with ThreadPoolExecutor(max_workers=2) as pool:
        try:
            a = pool.submit(_a2_capture, first)
            _a2_wait_for_blocked(e.db, 1)
            b = pool.submit(_a2_capture, second)
            _a2_wait_for_blocked(e.db, 2)
        finally:
            e.db.execute("commit")
        results = [a.result(timeout=30), b.result(timeout=30)]
    if withdraw_first:
        assert results[0][0] == "ok" and results[1][0] == "error"
        assert (
            e.db.execute(
                "select status from app_private.operation_configs where id=%s", (cfg.id,)
            ).fetchone()["status"]
            == "DRAFT"
        )
    else:
        assert all(status == "ok" for status, _ in results)
        assert (
            e.db.execute(
                "select status from app_private.operation_configs where id=%s", (cfg.id,)
            ).fetchone()["status"]
            == "ACTIVE"
        )
        assert not e.f.service.read(e.f.admin, "config_readiness", cfg.id)["ready_for_new_work"]


def test_a61_native_activation_audit_failure_is_atomic(activation_native):
    from provider_activation_fixture import activate, draft

    from app.agents.provider_configuration.crypto import ControlError

    e = activation_native
    cfg = draft(e)
    before = e.db.execute(
        "select id from app_private.operation_configs where status='ACTIVE'"
    ).fetchone()
    e.db.execute(
        "create function public.a61_fail_activate() returns trigger "
        "language plpgsql as $$ begin if "
        "new.action='operation.activated' then raise exception "
        "'Synthetic audit failure' using errcode='23514';end if;return "
        "new;end $$;create trigger a61_fail_activate before insert on "
        "app_private.audit_events for each row execute function "
        "public.a61_fail_activate()"
    )
    try:
        with pytest.raises(ControlError):
            activate(e, cfg)
        assert (
            e.db.execute(
                "select status from app_private.operation_configs where id=%s", (cfg.id,)
            ).fetchone()["status"]
            == "DRAFT"
        )
        assert (
            e.db.execute(
                "select id from app_private.operation_configs where status='ACTIVE'"
            ).fetchone()
            == before
        )
        assert (
            e.db.execute(
                (
                    "select count(*) as n from app_private.request_receipts where "
                    "user_id=%s and operation='ai_config:ACTIVATE_CONFIG'"
                ),
                (e.f.admin,),
            ).fetchone()["n"]
            == 0
        )
    finally:
        e.db.execute(
            "drop trigger a61_fail_activate on app_private.audit_events;drop "
            "function public.a61_fail_activate()"
        )


# Phase 9B.6: use the SAME isolated, fully migrated native server and real restricted logins.
def test_console_native_serialized_receipt_replay(native):
    from psycopg.types.json import Jsonb
    from test_admin_console import setup

    from app.operations.console import AccountStatus

    native.db.execute("alter role tn_operations_api login")
    users, repo = setup(native.db, lambda d, role: NativeCapability(d, role=role))
    admin, _, learner, _ = users
    body = AccountStatus(expected_status="ACTIVE", status="LOCKED", reason_code="SECURITY")
    key = uuid4()
    started = threading.Event()
    try:
        with ThreadPoolExecutor(max_workers=1) as pool:
            with repo.operations.transaction(admin) as c:
                first = c.execute(
                    "select app_private.console_command('account_status',%s,%s,%s) as value",
                    (learner, Jsonb(body.model_dump()), key),
                ).fetchone()["value"]

                def second():
                    started.set()
                    return repo.command(admin, "accounts", "account_status", learner, body, key)

                future = pool.submit(second)
                assert started.wait(5)
                deadline = time.monotonic() + 5
                blocked = False
                while time.monotonic() < deadline:
                    blocked = (
                        native.db.scalar("""select count(*) as id from pg_stat_activity
                        where usename='tn_operations_api' and wait_event_type='Lock'""")
                        > 0
                    )
                    if blocked:
                        break
                    time.sleep(0.01)
                assert blocked and not future.done()
            assert future.result(timeout=10) == first
        assert (
            native.db.scalar(
                """select count(*) as id from app_private.request_receipts
            where user_id=%s and idempotency_key=%s""",
                (admin, key),
            )
            == 1
        )
        assert len(repo.operations.pids) >= 2
    finally:
        repo.operations.close()
        repo.content.close()


def test_console_native_role_boundary_and_audit_rollback(native):
    from test_admin_console import setup

    from app.operations.console import AccountStatus

    native.db.execute("alter role tn_operations_api login")
    users, repo = setup(native.db, lambda d, role: NativeCapability(d, role=role))
    admin, expert, learner, _ = users
    key = uuid4()
    try:
        with pytest.raises(Exception) as e:
            repo.read(expert, "accounts")
        assert e.value.status_code == 403
        with pytest.raises(DatabaseUnavailable) as denied:
            with repo.content.transaction(expert) as c:
                c.execute("select app_private.console_read('accounts')")
        assert denied.value.__cause__.sqlstate == "42501"
        assert (
            native.db.scalar("""select has_table_privilege(
            'tn_operations','app_private.assessment_skill_states','SELECT')::int as id""")
            == 0
        )
        native.db.execute("""create function public.console_native_fail() returns trigger
            language plpgsql as $$begin if new.action like 'console.%' then
            raise exception 'synthetic audit failure';end if;return new;end$$""")
        native.db.execute("""create trigger console_native_fail before insert
            on app_private.audit_events for each row
            execute function public.console_native_fail()""")
        try:
            with pytest.raises(Exception):
                repo.command(
                    admin,
                    "accounts",
                    "account_status",
                    learner,
                    AccountStatus(
                        expected_status="ACTIVE", status="LOCKED", reason_code="SECURITY"
                    ),
                    key,
                )
            assert (
                native.db.scalar(
                    """select count(*) id from app_private.request_receipts
                where user_id=%s and idempotency_key=%s""",
                    (admin, key),
                )
                == 0
            )
            assert (
                native.db.execute(
                    "select account_status from public.profiles where id=%s", (learner,)
                ).fetchone()["account_status"]
                == "ACTIVE"
            )
        finally:
            native.db.execute("drop trigger console_native_fail on app_private.audit_events")
            native.db.execute("drop function public.console_native_fail()")
    finally:
        repo.operations.close()
        repo.content.close()


@pytest.fixture
def console_identity_case(native, request):
    """Only isolated synthetic rows; keep all activation/ownership/invariant triggers enabled."""
    import hashlib

    from test_admin_console import setup

    from app.operations.console import ReportDecision, SourceRetirement

    native.db.execute("alter role tn_operations_api login")
    users, repo = setup(native.db, lambda d, role: NativeCapability(d, role=role))
    admin, expert, _, _ = users
    action = request.param
    if action == "source_retire":
        text = "SYNTHETIC console identity concurrency source"
        checksum = hashlib.sha256(text.encode()).hexdigest()
        media = native.db.execute(
            """insert into app_private.media_objects
            (owner_id,object_key,content_type,byte_size,checksum,purpose,status)
            values(%s,%s,'text/plain',%s,%s,'SOURCE','READY') returning id""",
            (expert, f"synthetic-console/{uuid4()}", len(text.encode()), checksum),
        ).fetchone()["id"]
        target = native.db.execute(
            """insert into app_private.source_versions
            (version,title,media_object_id,license_note,checksum,created_by)
            values(1,'SYNTHETIC identity fence',%s,'SYNTHETIC fixture only',%s,%s)
            returning id""",
            (media, checksum, expert),
        ).fetchone()["id"]
        model = f"synthetic-console-{uuid4()}"
        native.db.execute(
            """insert into app_private.embedding_models(id,provider,model_name,dimensions)
            values(%s,'SYNTHETIC','SYNTHETIC-CONSOLE-ONLY',2)""",
            (model,),
        )
        native.db.execute(
            """insert into app_private.source_chunks
            (source_version_id,ordinal,text_body,locator,text_hash,embedding_model,embedding)
            values(%s,0,%s,'synthetic:0',%s,%s,'[1,0]')""",
            (target, text, checksum, model),
        )
        native.db.execute(
            """update app_private.source_versions set status='ACTIVE',activated_at=now()
            where id=%s""",
            (target,),
        )
        body = SourceRetirement(
            expected_status="ACTIVE", expected_checksum=checksum, reason_code="OUTDATED"
        )
        section, table, before, after = "sources", "source_versions", "ACTIVE", "RETIRED"
    else:
        exposure = native.db.execute(
            "select id,user_id from app_private.question_exposures order by id limit 1"
        ).fetchone()
        assert exposure is not None
        target = native.db.execute(
            """insert into app_private.question_reports(user_id,exposure_id,reason)
            values(%s,%s,'SYNTHETIC identity concurrency report') returning id""",
            (exposure["user_id"], exposure["id"]),
        ).fetchone()["id"]
        body = ReportDecision(
            expected_status="OPEN",
            status="RESOLVED",
            resolution="SYNTHETIC exact-version decision",
            reason_code="QUALITY",
        )
        section, table, before, after = "reports", "question_reports", "OPEN", "RESOLVED"
    case = SimpleNamespace(
        db=native.db,
        repo=repo,
        admin=admin,
        expert=expert,
        action=action,
        section=section,
        table=table,
        target=target,
        body=body,
        before=before,
        after=after,
        key=uuid4(),
    )
    try:
        yield case
    finally:
        repo.operations.close()
        repo.content.close()


def console_identity_body(case, change, *, restore=False):
    from app.operations.console import AccountRole, AccountStatus

    if change == "lock":
        return "account_status", AccountStatus(
            expected_status="LOCKED" if restore else "ACTIVE",
            status="ACTIVE" if restore else "LOCKED",
            reason_code="SECURITY",
        )
    return "account_role", AccountRole(
        expected_status="ACTIVE",
        expected_roles=["learner"] if restore else ["expert", "learner"],
        role="expert",
        grant=restore,
        reason_code="SECURITY",
    )


def console_native_call(database, actor, action, target, body, key, point=None):
    """Exercise the guarded SQL with a real restricted connection and record its exact PID."""
    from psycopg.types.json import Jsonb

    with database.transaction(actor) as c:
        if point is not None:
            point["pid"] = c.info.backend_pid
            point["ready"].set()
        return c.execute(
            "select app_private.console_command(%s,%s,%s,%s) as value",
            (action, target, Jsonb(body.model_dump(mode="json")), key),
        ).fetchone()["value"]


def console_identity_assert(case, *, changed):
    # Table names are fixture constants, never request-derived.
    assert case.db.execute(
        f"select status from app_private.{case.table} where id=%s", (case.target,)
    ).fetchone()["status"] == (case.after if changed else case.before)
    assert case.db.scalar(
        """select count(*) id from app_private.request_receipts
        where user_id=%s and operation=%s and idempotency_key=%s""",
        (case.expert, f"console.{case.action}", case.key),
    ) == int(changed)
    assert case.db.scalar(
        """select count(*) id from app_private.audit_events
        where actor_user_id=%s and action=%s and entity_id=%s and outcome='SUCCESS'""",
        (case.expert, f"console.{case.action}", case.target),
    ) == int(changed)


@pytest.mark.parametrize(
    "console_identity_case", ["source_retire", "report_resolve"], indirect=True
)
@pytest.mark.parametrize("change", ["revoke", "lock"])
def test_console_native_revocation_committed_first_blocks_mutation(console_identity_case, change):
    from psycopg.types.json import Jsonb

    e = console_identity_case
    action, body = console_identity_body(e, change)
    point = {"ready": threading.Event()}
    with ThreadPoolExecutor(max_workers=1) as pool:
        with e.repo.operations.transaction(e.admin) as c:
            c.execute(
                "select app_private.console_command(%s,%s,%s,%s)",
                (action, e.expert, Jsonb(body.model_dump(mode="json")), uuid4()),
            )
            attempt = pool.submit(
                console_native_call,
                e.repo.content,
                e.expert,
                e.action,
                e.target,
                e.body,
                e.key,
                point,
            )
            assert point["ready"].wait(5)
            wait_for_block(e.db, point["pid"], c.info.backend_pid)
            assert not attempt.done()
        # The identity change commits before the waiting call can check current authorization.
        with pytest.raises(DatabaseUnavailable) as denied:
            attempt.result(timeout=10)
        assert denied.value.__cause__.sqlstate == "42501"
    console_identity_assert(e, changed=False)


@pytest.mark.parametrize(
    "console_identity_case", ["source_retire", "report_resolve"], indirect=True
)
@pytest.mark.parametrize("change", ["revoke", "lock"])
def test_console_native_authorized_waiter_finishes_before_revocation(console_identity_case, change):
    from fastapi import HTTPException

    e = console_identity_case
    writer, revoker = {"ready": threading.Event()}, {"ready": threading.Event()}
    action, body = console_identity_body(e, change)
    with ThreadPoolExecutor(max_workers=2) as pool:
        # Restricted blocker holds ONLY the downstream resource, never requests identity.
        with e.repo.content.transaction(e.expert) as blocker:
            if e.action == "source_retire":
                blocker.execute("select pg_advisory_xact_lock(247,8)")
            else:
                blocker.execute(
                    "select id from app_private.question_reports where id=%s for update",
                    (e.target,),
                )
            command = pool.submit(
                console_native_call,
                e.repo.content,
                e.expert,
                e.action,
                e.target,
                e.body,
                e.key,
                writer,
            )
            assert writer["ready"].wait(5)
            wait_for_block(e.db, writer["pid"], blocker.info.backend_pid)
            revoke = pool.submit(
                console_native_call,
                e.repo.operations,
                e.admin,
                action,
                e.expert,
                body,
                uuid4(),
                revoker,
            )
            assert revoker["ready"].wait(5)
            wait_for_block(e.db, revoker["pid"], writer["pid"])
            assert len({blocker.info.backend_pid, writer["pid"], revoker["pid"]}) == 3
            assert not command.done() and not revoke.done()
        result = command.result(timeout=10)
        assert result == {"id": str(e.target), "status": e.after}
        assert revoke.result(timeout=10) == {"id": str(e.expert), "status": "APPLIED"}
    console_identity_assert(e, changed=True)
    # Historical receipt survives, but the revoked/locked actor cannot retrieve it.
    with pytest.raises(HTTPException) as denied:
        e.repo.command(e.expert, e.section, e.action, e.target, e.body, e.key)
    assert denied.value.status_code == 403
    console_identity_assert(e, changed=True)
    # Explicit authorized restore permits the original immutable replay, not a second mutation.
    restore_action, restore_body = console_identity_body(e, change, restore=True)
    e.repo.command(e.admin, "accounts", restore_action, e.expert, restore_body, uuid4())
    assert e.repo.command(e.expert, e.section, e.action, e.target, e.body, e.key) == result
    console_identity_assert(e, changed=True)


@pytest.mark.parametrize("mode", ["EXPLORATORY", "CALIBRATED"])
def test_native_reviewed_ai_research_is_only_usable_for_provisional_exploration(fresh_native, mode):
    from copy import deepcopy

    from adaptive_fixture import install_adaptive

    e = SimpleNamespace(**vars(fresh_native))
    e.settings = deepcopy(e.settings)
    kind = "PROVISIONAL" if mode == "EXPLORATORY" else "CALIBRATED"
    e.settings["assessment_service"]["parameter_kind"] = kind
    questions = add_synthetic_questions(
        e.db,
        e.skills,
        e.expert,
        parameter_kind=kind,
        question_scope="RESEARCH",
        question_origin="AI",
    )
    install_adaptive(e, measurement_mode=mode)
    if mode == "EXPLORATORY":
        s = e.service.start(e.user, e.goal, uuid4())
        assert s.measurement_mode == mode
        while s.status == "ACTIVE":
            s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
        assert not s.result_available and all(x.theta_hat is None for x in s.results)
        assert all(x.status == "INSUFFICIENT" for x in s.results)
    else:
        # Direct restricted SQL cannot place a reviewed/calibrated RESEARCH item in
        # a formal session, even though the same user also has operational items.
        q, parameter = questions[0]
        with pytest.raises(DatabaseUnavailable) as error:
            with e.repository.transaction(e.user) as c:
                assessment = c.execute(
                    """insert into app_private.assessments
                    (goal_id,config_id,mode,scope_snapshot,expires_at)
                    values(%s,%s,'INITIAL','{}',now()+interval '1 hour') returning id""",
                    (e.goal, e.config),
                ).fetchone()["id"]
                c.execute(
                    """insert into app_private.assessment_candidates
                    select %s,id,%s,family_key from app_private.question_versions where id=%s""",
                    (assessment, parameter, q),
                )
        assert error.value.__cause__.sqlstate == "23514"

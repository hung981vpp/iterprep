"""Disposable synthetic console contracts; no operational fixtures or external calls."""

import json
from datetime import datetime
from uuid import uuid4

import pytest
from pg_support import Bridge, Database
from pydantic import ValidationError

from app.operations.console import AccountRole, AccountStatus, ConsoleRepository


def setup(db, factory=Database):
    users = [uuid4() for _ in range(4)]
    for u in users:
        db.execute("insert into auth.users(id,raw_user_meta_data) values(%s,'{}')", (u,))
    for u, role in ((users[0], "admin"), (users[1], "expert"), (users[3], "admin")):
        db.execute("insert into app_private.user_roles(user_id,role_code) values(%s,%s)", (u, role))
    return users, ConsoleRepository(factory(db, "tn_operations"), factory(db, "tn_content"))


@pytest.fixture
def env():
    db = Bridge()
    try:
        users, repo = setup(db)
        yield db, users, repo
    finally:
        db.close()


def test_projection_rbac_and_no_private_fields(env):
    _, (admin, expert, learner, _), repo = env
    overview = repo.read(admin, "overview")
    assert overview["accounts"] == 4 and overview["cost_status"] == "UNAVAILABLE"
    for section in ("accounts", "audit", "imports"):
        page = repo.read(admin, section)
        assert "items" in page
        raw = json.dumps(page)
        assert all(k not in raw for k in ("request_data", "correct_option", "password", "email"))
        with pytest.raises(Exception) as e:
            repo.read(expert, section)
        assert e.value.status_code == 403
    for section in ("sources", "reports"):
        assert repo.read(expert, section)["items"] == []
        for actor in (admin, learner):
            with pytest.raises(Exception) as e:
                repo.read(actor, section)
            assert e.value.status_code == 403


def test_account_cas_replay_and_locked_actor(env):
    db, (admin, _, learner, _), repo = env
    body = AccountStatus(expected_status="ACTIVE", status="LOCKED", reason_code="SECURITY")
    key = uuid4()
    first = repo.command(admin, "accounts", "account_status", learner, body, key)
    assert repo.command(admin, "accounts", "account_status", learner, body, key) == first
    assert db.scalar("select count(*) id from app_private.request_receipts") == 1
    with pytest.raises(Exception) as e:
        repo.command(
            admin,
            "accounts",
            "account_status",
            learner,
            body.model_copy(update={"status": "ACTIVE"}),
            key,
        )
    assert e.value.status_code == 409
    with pytest.raises(Exception) as e:
        repo.command(admin, "accounts", "account_status", learner, body, uuid4())
    assert e.value.status_code == 409
    db.execute("update public.profiles set account_status='LOCKED' where id=%s", (admin,))
    with pytest.raises(Exception) as e:
        repo.read(admin, "accounts")
    assert e.value.status_code == 403


def test_role_cas_last_admin_and_atomic_receipts(env):
    db, (admin, expert, learner, other_admin), repo = env
    role = AccountRole(
        expected_status="ACTIVE",
        expected_roles=["learner"],
        role="expert",
        grant=True,
        reason_code="ADMINISTRATIVE",
    )
    repo.command(admin, "accounts", "account_role", learner, role, uuid4())
    with pytest.raises(Exception) as e:
        repo.command(admin, "accounts", "account_role", learner, role, uuid4())
    assert e.value.status_code == 409
    with pytest.raises(Exception) as e:
        repo.command(expert, "accounts", "account_role", learner, role, uuid4())
    assert e.value.status_code == 403
    db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='admin'", (other_admin,)
    )
    before = db.scalar("select count(*) id from app_private.request_receipts")
    with pytest.raises(Exception) as e:
        repo.command(
            admin,
            "accounts",
            "account_status",
            admin,
            AccountStatus(expected_status="ACTIVE", status="LOCKED", reason_code="SECURITY"),
            uuid4(),
        )
    assert e.value.status_code == 409
    assert db.scalar("select count(*) id from app_private.request_receipts") == before
    assert repo.read(admin, "overview")["locked_accounts"] == 0


def test_direct_sql_no_capability_escalation_and_bounded_input(env):
    db, (admin, expert, learner, _), _ = env
    for role, actor, section in (
        ("tn_learning", learner, "accounts"),
        ("tn_content", admin, "accounts"),
        ("tn_operations", expert, "sources"),
    ):
        with pytest.raises(Exception):
            with Database(db, role).transaction(actor) as c:
                c.execute("select app_private.console_read(%s)", (section,))
    for size in (None, 0, 101):
        with pytest.raises(Exception):
            with Database(db, "tn_operations").transaction(admin) as c:
                c.execute("select app_private.console_read('accounts',null,%s)", (size,))
    with pytest.raises(ValidationError):
        AccountStatus(
            expected_status="ACTIVE", status="LOCKED", reason_code="secret arbitrary text"
        )


def test_audit_projection_does_not_echo_arbitrary_details(env):
    db, (admin, _, _, _), repo = env
    db.execute(
        """insert into app_private.audit_events
        (actor_user_id,action,entity_type,entity_id,details,outcome)
        values(%s,'fixture.safe','fixture',%s,%s,'SUCCESS')""",
        (
            admin,
            uuid4(),
            json.dumps({"raw_context": "SYNTHETIC_SECRET_CANARY", "reason_code": "bad-canary"}),
        ),
    )
    text = json.dumps(repo.read(admin, "audit"))
    assert "SYNTHETIC_SECRET_CANARY" not in text and "bad-canary" not in text


def test_expert_reports_resolution_exact_version_replay_and_rollback():
    from ai_fixture import setup_ai

    from app.operations.console import ReportDecision

    db = Bridge()
    try:
        e = setup_ai(db, lambda d, role="tn_assessment": Database(d, role))
        repo = ConsoleRepository(Database(db, "tn_operations"), Database(db, "tn_content"))
        exposure = db.execute(
            "select id,question_version_id from app_private.question_exposures limit 1"
        ).fetchone()
        reviews_before = db.scalar("select count(*) id from app_private.question_reviews")
        report = db.execute(
            """insert into app_private.question_reports(user_id,exposure_id,reason)
            values(%s,%s,'SYNTHETIC ambiguous wording') returning id""",
            (e.user, exposure["id"]),
        ).fetchone()["id"]
        row = repo.read(e.expert, "reports")["items"][0]
        assert row["question_version_id"] == str(exposure["question_version_id"])
        body = ReportDecision(
            expected_status="OPEN",
            status="RESOLVED",
            resolution="Reviewed exact version; no score changes.",
            reason_code="QUALITY",
        )
        key = uuid4()
        result = repo.command(e.expert, "reports", "report_resolve", report, body, key)
        assert repo.command(e.expert, "reports", "report_resolve", report, body, key) == result
        with pytest.raises(Exception) as ex:
            repo.command(e.user, "reports", "report_resolve", report, body, uuid4())
        assert ex.value.status_code == 403
        with pytest.raises(Exception) as ex:
            repo.command(e.expert, "reports", "report_resolve", report, body, uuid4())
        assert ex.value.status_code == 409
        assert db.scalar("select count(*) id from app_private.question_reviews") == reviews_before
    finally:
        db.close()


def test_source_withdrawal_and_owner_scope_no_raw_chunks():
    from ai_fixture import setup_ai, source
    from psycopg.types.json import Jsonb

    from app.operations.console import SourceRetirement

    db = Bridge()
    try:
        e = setup_ai(db, lambda d, role="tn_assessment": Database(d, role))
        repo = ConsoleRepository(Database(db, "tn_operations"), Database(db, "tn_content"))
        src, _, _ = source(e)
        before = repo.read(e.expert, "sources")["items"][0]
        assert before["status"] == "ACTIVE" and "text_body" not in json.dumps(before)
        body = SourceRetirement(
            expected_status="ACTIVE", expected_checksum=before["checksum"], reason_code="OUTDATED"
        )
        key = uuid4()
        assert (
            repo.command(e.expert, "sources", "source_retire", src["id"], body, key)["status"]
            == "RETIRED"
        )
        assert (
            repo.command(e.expert, "sources", "source_retire", src["id"], body, key)["status"]
            == "RETIRED"
        )
        assert db.scalar("select count(*) id from app_private.source_chunks") > 0
        sid = uuid4()
        db.execute(
            """insert into app_private.source_versions
            (id,version,title,origin_uri,license_note,checksum,created_by,processing_meta)
            values(%s,1,'Private pending','https://example.invalid','SYNTHETIC',%s,%s,%s)""",
            (sid, "a" * 64, e.expert, Jsonb({"private_media_id": str(uuid4())})),
        )
        other = uuid4()
        db.execute("insert into auth.users(id,raw_user_meta_data) values(%s,'{}')", (other,))
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')", (other,)
        )
        assert str(sid) not in json.dumps(repo.read(other, "sources"))
    finally:
        db.close()


def test_audit_failure_rolls_back_mutation_and_receipt(env):
    db, (admin, _, learner, _), repo = env
    db.execute("""create function public.console_fail() returns trigger language plpgsql as $$
        begin if new.action like 'console.%' then raise exception 'synthetic audit failure';
        end if;return new;end $$""")
    db.execute("""create trigger console_fail before insert on app_private.audit_events
        for each row execute function public.console_fail()""")
    with pytest.raises(Exception):
        repo.command(
            admin,
            "accounts",
            "account_status",
            learner,
            AccountStatus(expected_status="ACTIVE", status="LOCKED", reason_code="SECURITY"),
            uuid4(),
        )
    assert db.scalar("select count(*) id from app_private.request_receipts") == 0
    assert db.scalar("select count(*) id from public.profiles where account_status='LOCKED'") == 0


def test_http_console_authorization_and_strict_contract(env):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient

    from app.identity.dependencies import get_current_user
    from app.identity.principal import Principal
    from app.operations.console import router

    db, (admin, expert, learner, _), repo = env
    app = FastAPI()
    app.include_router(router, prefix="/v1")
    app.state.console_repository = repo
    actor = [expert]
    app.dependency_overrides[get_current_user] = lambda: Principal(
        actor[0], uuid4(), None, None, None
    )
    with TestClient(app) as client:
        r = client.get("/v1/admin/console/accounts")
        assert r.status_code == 403 and r.headers["cache-control"] == "no-store"
        assert client.get("/v1/admin/console/reports").status_code == 200
        actor[0] = admin
        assert client.get("/v1/admin/console/accounts").status_code == 200
        assert client.get("/v1/admin/console/accounts?limit=101").status_code == 422
        assert (
            client.post(
                f"/v1/admin/console/accounts/{learner}/status",
                headers={"Idempotency-Key": str(uuid4())},
                json={
                    "expected_status": "ACTIVE",
                    "status": "LOCKED",
                    "reason_code": "SECURITY",
                    "is_admin": True,
                },
            ).status_code
            == 422
        )
        assert db.scalar("select count(*) id from app_private.request_receipts") == 0


@pytest.mark.parametrize(
    ("metadata", "expected"),
    [
        (
            {"avatar_url": "https://lh3.googleusercontent.com/a/SYNTHETIC=s96-c"},
            "https://lh3.googleusercontent.com/a/SYNTHETIC=s96-c",
        ),
        (
            {"picture": "https://lh4.googleusercontent.com/a/SYNTHETIC"},
            "https://lh4.googleusercontent.com/a/SYNTHETIC",
        ),
        (
            {"avatar_url": "invalid", "picture": "https://lh3.googleusercontent.com/a/OK"},
            "https://lh3.googleusercontent.com/a/OK",
        ),
        ({"avatar_url": "http://lh3.googleusercontent.com/a/NO"}, None),
        ({"avatar_url": "https://lh3.googleusercontent.com.evil.test/a/NO"}, None),
        ({"avatar_url": {"secret": "SYNTHETIC"}}, None),
        ({"avatar_url": "https://lh3.googleusercontent.com/a/" + "x" * 2048}, None),
        ({}, None),
    ],
)
def test_account_avatars_are_bounded_display_metadata(env, metadata, expected):
    from psycopg.types.json import Jsonb

    db, (admin, _, learner, _), repo = env
    db.execute(
        "update auth.users set raw_user_meta_data=%s where id=%s",
        (Jsonb(metadata | {"access_token": "SYNTHETIC_PRIVATE_CANARY"}), learner),
    )
    rows = repo.read(admin, "accounts", limit=100)["items"]
    row = next(r for r in rows if r["id"] == str(learner))
    assert row["avatar_url"] == expected
    assert set(row) == {
        "id",
        "display_name",
        "account_status",
        "updated_at",
        "roles",
        "avatar_url",
        "last_mobile_login_at",
    }
    assert row["last_mobile_login_at"] is None
    assert "SYNTHETIC_PRIVATE_CANARY" not in json.dumps(rows)
    assert row["roles"] == ["learner"]


def test_avatar_projection_does_not_grant_runtime_auth_access(env):
    db, (admin, expert, _, _), repo = env
    assert "items" in repo.read(admin, "accounts")
    with pytest.raises(Exception) as denied:
        repo.read(expert, "accounts")
    assert denied.value.status_code == 403
    with pytest.raises(Exception):
        with Database(db, "tn_operations").transaction(admin) as c:
            c.execute("select raw_user_meta_data from auth.users")


def test_mobile_login_replay_projection_and_profile_timestamp(env):
    from app.identity.repository import PostgresAccountRepository

    db, (admin, expert, learner, _), console = env
    accounts = PostgresAccountRepository(Database(db, "tn_identity"))
    before = db.scalar("select updated_at as id from public.profiles where id=%s", (learner,))
    session = uuid4()
    first = accounts.record_mobile_login(learner, session)
    assert first is not None
    assert accounts.record_mobile_login(learner, session) == first
    assert db.scalar("select count(*) id from app_private.mobile_login_receipts") == 1
    assert (
        db.scalar("select updated_at as id from public.profiles where id=%s", (learner,)) == before
    )
    rows = console.read(admin, "accounts", limit=100)["items"]
    row = next(r for r in rows if r["id"] == str(learner))
    assert datetime.fromisoformat(row["last_mobile_login_at"]) == datetime.fromisoformat(first)
    assert str(session) not in json.dumps(rows)
    assert next(r for r in rows if r["id"] == str(expert))["last_mobile_login_at"] is None
    latest = accounts.record_mobile_login(learner, uuid4())
    assert latest >= first
    assert datetime.fromisoformat(
        next(
            r
            for r in console.read(admin, "accounts", limit=100)["items"]
            if r["id"] == str(learner)
        )["last_mobile_login_at"]
    ) == datetime.fromisoformat(latest)


def test_mobile_login_is_self_only_server_timed_and_immutable(env):
    from app.identity.repository import PostgresAccountRepository

    db, (admin, expert, learner, _), console = env
    accounts = PostgresAccountRepository(Database(db, "tn_identity"))
    accounts.record_mobile_login(learner, uuid4())
    with Database(db, "tn_identity").transaction(expert, read_only=True) as c:
        assert (
            c.execute("select count(*) id from app_private.mobile_login_receipts").fetchone()["id"]
            == 0
        )
    for statement, params in [
        (
            "insert into app_private.mobile_login_receipts(user_id,session_id) values(%s,%s)",
            (expert, uuid4()),
        ),
        (
            "insert into app_private.mobile_login_receipts(user_id,session_id,recorded_at) "
            "values(%s,%s,now())",
            (learner, uuid4()),
        ),
        ("update app_private.mobile_login_receipts set recorded_at=now()", ()),
        ("delete from app_private.mobile_login_receipts", ()),
    ]:
        with pytest.raises(Exception):
            with Database(db, "tn_identity").transaction(learner) as c:
                c.execute(statement, params)
    for role in ("tn_operations", "tn_content", "tn_learning", "authenticated", "anon"):
        with pytest.raises(Exception):
            with Database(db, role).transaction(admin) as c:
                c.execute("select session_id from app_private.mobile_login_receipts")
    with pytest.raises(Exception) as denied:
        console.read(expert, "accounts")
    assert denied.value.status_code == 403
    db.execute("update public.profiles set account_status='LOCKED' where id=%s", (learner,))
    assert accounts.record_mobile_login(learner, uuid4()) is None
    assert db.scalar("select count(*) id from app_private.mobile_login_receipts") == 1

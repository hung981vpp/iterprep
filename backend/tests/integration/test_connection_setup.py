"""Disposable DB only: isolation, real evidence gates and additive migration."""

from contextlib import contextmanager
from types import SimpleNamespace
from uuid import UUID, uuid4

import psycopg
import pytest
from pg_support import Bridge, Database
from provider_configuration_fixture import allow_probe, fixture
from provider_runtime_fixture import worker

from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest
from app.agents.provider_configuration.crypto import ControlError
from app.agents.provider_configuration.setup import ConnectionSetupWorker
from app.agents.provider_runtime.contracts import PROBE_UNIT
from app.core.database import DatabaseUnavailable


@pytest.fixture(scope="module")
def bridge():
    db = Bridge()
    yield db
    db.close()


@pytest.fixture
def f(bridge, tmp_path):
    f = fixture(bridge, tmp_path, lambda db, role: Database(db, role))
    f.service.setup_enabled = True
    f.provider = UUID(f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), f.draft)["id"])
    f.session = uuid4()
    return f


def start(f, *, session=None, key=None):
    return f.service.connection_setup(
        f.admin, session or f.session, "START", identity=f.provider, key=key or uuid4()
    )


def coordinator(f):
    def no_network(*args, **kwargs):
        raise AssertionError("No unauthorized upstream calls")

    probes = SimpleNamespace(
        allow_live=True,
        resolver=SimpleNamespace(factory=SimpleNamespace(evidence_class="LIVE_COMPATIBILITY")),
        work_once=no_network,
    )

    class OperatorDatabase:
        @contextmanager
        def transaction(self, actor):
            try:
                with f.operator.database.transaction(actor) as c:
                    yield c
            except psycopg.Error as error:
                raise DatabaseUnavailable from error

    return ConnectionSetupWorker(OperatorDatabase(), f.service, probes)


def test_replay_and_read_are_session_scoped(f):
    key = uuid4()
    queued = start(f, key=key)
    assert start(f, key=key) == start(f) == queued

    def read(sid):
        return f.service.connection_setup(f.admin, sid, "READ", identity=UUID(queued["id"]))

    assert read(f.session) == queued
    with pytest.raises(ControlError, match="resource_not_found"):
        read(uuid4())
    with pytest.raises(ControlError, match="configuration_conflict"):
        start(f, session=uuid4())
    assert set(queued) == {
        "id",
        "provider_id",
        "status",
        "phase",
        "result_code",
        "active_config_id",
    }
    assert queued["status"] == "QUEUED" and queued["active_config_id"] is None


def test_disabled_server_does_not_enqueue(f):
    f.service.setup_enabled = False
    with pytest.raises(ControlError, match="setup_worker_unavailable"):
        start(f)
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_connection_setups where environment=%s",
            (f.environment,),
        ).fetchone()["n"]
        == 0
    )


def test_non_admin_cannot_start(f):
    with pytest.raises(ControlError, match="forbidden"):
        f.service.connection_setup(uuid4(), uuid4(), "START", identity=f.provider, key=uuid4())


def test_missing_grant_does_not_call_upstream_or_activate(f):
    start(f)
    result = coordinator(f).work_once()
    assert result["status"] == "FAILED"
    assert result["result_code"] == "setup_test_authorization_missing"
    assert result["active_config_id"] is None
    assert (
        f.db.execute(
            "select state from app_private.ai_provider_versions where id=%s", (f.provider,)
        ).fetchone()["state"]
        == "DRAFT"
    )


def test_removed_admin_cannot_be_claimed(f):
    start(f)
    f.db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='admin'", (f.admin,)
    )
    with pytest.raises(ControlError, match="setup_worker_unavailable"):
        coordinator(f).work_once()


def test_changed_operation_epoch_prevents_network(f):
    start(f)
    f.db.execute(
        "update app_private.ai_operator_policy_heads set operation_epoch=operation_epoch+1 "
        "where environment='_catalog'"
    )
    assert coordinator(f).work_once()["status"] == "FAILED"


def test_success_requires_active_configuration(f):
    start(f)
    w = coordinator(f)
    request = w.command("CLAIM")
    with pytest.raises(ControlError, match="setup_worker_unavailable"):
        w.command(
            "FINISH",
            request,
            status="SUCCEEDED",
            result_code="setup_enabled",
            active_config_id=None,
        )


def test_without_explicit_live_authority_worker_does_not_claim(f):
    start(f)
    w = coordinator(f)
    w.probes.allow_live = False
    assert w.work_once()["status"] == "BLOCKED"
    assert w.command("CLAIM")["status"] == "RUNNING"


def test_exact_probe_claim_does_not_consume_an_unrelated_job_or_retry(f):
    b, permit = allow_probe(
        f,
        f.provider,
        budget_overrides={"unit_definition_id": PROBE_UNIT},
        permit_overrides={"unit_definition_id": PROBE_UNIT},
    )
    jobs = [
        f.service.mutate(
            f.admin,
            "QUEUE_TEST",
            uuid4(),
            ProbeRequest(
                probe_kind=kind,
                budget_policy_id=UUID(b["id"]),
                permit_id=permit,
                reservation_units=1,
                deadline_seconds=30,
                reason="SYNTHETIC ONLY",
            ),
            identity=f.provider,
        )
        for kind in ("PLAN", "GENERATE")
    ]
    w, factory = worker(f, lambda db, role: Database(db, role))
    outcome = w.work_once(f.admin, job_id=UUID(jobs[1]["id"]))
    assert outcome["status"] == "FAILED" and outcome["result_code"] == "synthetic_contract_only"
    assert (
        f.db.execute(
            "select status from app_private.ai_admin_jobs where id=%s", (jobs[0]["id"],)
        ).fetchone()["status"]
        == "QUEUED"
    )
    assert len(factory.calls) == 1
    assert w.work_once(f.admin, job_id=UUID(jobs[1]["id"])) is None
    assert len(factory.calls) == 1


def test_read_expiration_does_not_write_and_clients_cannot_update_table(f):
    item = start(f)
    f.db.execute(
        "update app_private.ai_connection_setups set deadline_at=clock_timestamp()-interval '1s' "
        "where id=%s",
        (item["id"],),
    )
    observed = f.service.connection_setup(f.admin, f.session, "READ", identity=UUID(item["id"]))
    assert observed["status"] == "FAILED" and observed["result_code"] == "setup_expired"
    assert (
        f.db.execute(
            "select status from app_private.ai_connection_setups where id=%s", (item["id"],)
        ).fetchone()["status"]
        == "QUEUED"
    )
    for role in ("anon", "authenticated", "service_role", "tn_operations"):
        assert (
            f.db.execute(
                "select has_table_privilege(%s,'app_private.ai_connection_setups','UPDATE') as ok",
                (role,),
            ).fetchone()["ok"]
            is False
        )


def test_activation_uses_guarded_config_and_keeps_test_scope_distinct(f):
    from provider_activation_fixture import draft, setup

    # Legitimate TEST-only proofs/index from the existing isolated fixture.
    # No live observations or OPERATIONAL verifications are inserted or fabricated.
    e = setup(f, lambda db, role: Database(db, role))
    cfg = draft(e)
    f.provider = e.providers["GENERATION"]
    start(f)
    w = coordinator(f)
    request = w.command("CLAIM")
    provider = f.db.execute(
        "select * from app_private.ai_provider_versions where id=%s", (f.provider,)
    ).fetchone()
    config_id = w.activate(request, provider)
    assert config_id == str(cfg.id)
    result = w.command(
        "FINISH",
        request,
        status="SUCCEEDED",
        result_code="setup_enabled",
        active_config_id=config_id,
    )
    assert result["status"] == "SUCCEEDED"
    visible = f.service.read(f.admin, "provider", f.provider)["provider"]
    assert visible["data_scope"] == "TEST" and visible["enabled_for_app"] is False

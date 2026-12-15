"""Real guarded TEST promotion; synthetic observations never verify operational providers."""

from uuid import UUID, uuid4

import pytest
from pg_support import Bridge, Database
from provider_activation_fixture import activate, draft, setup, verify
from provider_configuration_fixture import fixture

from app.agents.provider_configuration.crypto import ControlError


@pytest.fixture(scope="module")
def bridge():
    db = Bridge()
    yield db
    db.close()


@pytest.fixture
def e(bridge, tmp_path):
    f = fixture(bridge, tmp_path, lambda db, role: Database(db, role))
    return setup(f, lambda db, role: Database(db, role))


def test_legitimate_guarded_test_activation_and_policy_restore(e):
    from app.agents.service import AIService
    from app.rag.indexes.config import ManagedConfig

    cfg = draft(e)
    preview = e.f.service.impact(e.f.admin, "ACTIVATE", cfg.id)
    key = uuid4()
    result = activate(e, cfg, key, preview)
    assert result["status"] == "ACTIVE"
    assert activate(e, cfg, key, preview) == result
    ai = AIService(
        e.database_factory(e.db, "tn_agents"), None, resolver=cfg.resolver, allow_test=True
    )
    with ai.db.transaction(e.f.admin, read_only=True) as c:
        row, policy = ai.policy(c)
    restored = ManagedConfig.model_validate_json(
        __import__("json").dumps(row["settings"]["ai_agent"])
    )
    assert str(restored.verifications.generation.id) == str(cfg.binding.generation_verification.id)
    assert policy.purpose == "TEST"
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


def test_legitimate_test_provider_verification_and_receipt_replay(e):
    key = uuid4()
    g = verify(e, "GENERATION", key)
    emb = verify(e, "EMBEDDING")
    assert g["state"] == emb["state"] == "VERIFIED"
    assert g["data_scope"] == emb["data_scope"] == "TEST"
    assert verify(e, "GENERATION", key) == g
    assert len(e.factory.calls) == 4
    assert (
        e.db.execute(
            "select count(*) as n from app_private.ai_provider_verifications where environment=%s",
            (e.f.environment,),
        ).fetchone()["n"]
        == 2
    )
    assert (
        e.db.execute(
            (
                "select count(*) as n from app_private.ai_admin_jobs where "
                "environment=%s and status='SUCCEEDED'"
            ),
            (e.f.environment,),
        ).fetchone()["n"]
        == 0
    )


def test_synthetic_evidence_cannot_promote_operational_provider(bridge, tmp_path):
    f = fixture(bridge, tmp_path, lambda db, role: Database(db, role))
    e = setup(f, lambda db, role: Database(db, role), scope="OPERATIONAL")
    with pytest.raises(ControlError, match="configuration_not_eligible"):
        verify(e, "GENERATION")
    assert (
        e.db.execute(
            "select state from app_private.ai_provider_versions where id=%s",
            (e.providers["GENERATION"],),
        ).fetchone()["state"]
        == "DRAFT"
    )


@pytest.mark.parametrize(
    "change", ["credential", "wrong-check", "missing-check", "future", "actor"]
)
def test_bad_operator_acceptance_cannot_create_proof(e, change):
    import copy
    import time

    security = copy.deepcopy(e.security)
    security.update(id=str(uuid4()), version=4)
    grant = security["provider_acceptances"][0]
    if change == "credential":
        grant["credential_id"] = str(uuid4())
    if change == "wrong-check":
        grant["checks"]["PLAN"] = e.checks["EMBEDDING"]["EMBEDDING_SINGLE"]
    if change == "missing-check":
        grant["checks"]["PLAN"] = str(uuid4())
    if change == "future":
        grant["valid_from"] = int(time.time()) + 60
    if change == "actor":
        grant["actor_scope"]["actor_ids"] = [str(uuid4())]
    e.f.command("REGISTER_SECURITY", e.f.signed(security))
    e.f.command("HEAD_SECURITY", {"id": security["id"]})
    e.security = security
    e.acceptances = security["provider_acceptances"]
    with pytest.raises(ControlError):
        verify(e, "GENERATION")
    assert (
        e.db.execute(
            "select count(*) as n from app_private.ai_provider_verifications where environment=%s",
            (e.f.environment,),
        ).fetchone()["n"]
        == 0
    )


def test_verification_expiry_is_deterministic_and_proof_is_immutable(e):
    import psycopg

    result = verify(e, "GENERATION")
    vid = result["verification_ref"]["id"]
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute(
            "select app_private.ai_verification(%s,to_timestamp(%s))",
            (vid, e.acceptances[0]["valid_until"] + 1),
        )
    with pytest.raises(psycopg.errors.CheckViolation):
        e.db.execute(
            "update app_private.ai_provider_verifications set body='{}' where id=%s", (vid,)
        )


def test_revoked_acceptance_and_tampered_policy_trust_block_activation(e):
    import json

    cfg = draft(e)
    path = e.f.path / "trust.json"
    trusted = json.loads(path.read_text())
    trusted["test-signing"]["state"] = "REVOKED"
    path.write_text(json.dumps(trusted))
    with pytest.raises(ControlError, match="operator_policy_unavailable"):
        activate(e, cfg)
    trusted["test-signing"]["state"] = "TRUSTED"
    path.write_text(json.dumps(trusted))
    e.f.command("REVOKE_SECURITY", {"id": e.security["id"]})
    with pytest.raises(ControlError):
        activate(e, cfg)
    assert (
        e.db.execute(
            "select status from app_private.operation_configs where id=%s", (cfg.id,)
        ).fetchone()["status"]
        == "DRAFT"
    )


def test_audit_failure_rolls_back_proof_credential_and_receipt(e):
    e.db.execute(
        "create function public.a61_bad_audit() returns trigger language "
        "plpgsql as $$ begin if new.action='provider.verified' then "
        "raise exception 'SYNTHETIC audit failure' using "
        "errcode='23514';end if;return new;end $$"
    )
    e.db.execute(
        "create trigger a61_bad_audit before insert on "
        "app_private.audit_events for each row execute function "
        "public.a61_bad_audit()"
    )
    try:
        with pytest.raises(ControlError):
            verify(e, "GENERATION")
        assert (
            e.db.execute(
                "select state from app_private.ai_provider_versions where id=%s",
                (e.providers["GENERATION"],),
            ).fetchone()["state"]
            == "DRAFT"
        )
        assert (
            e.db.execute(
                (
                    "select count(*) as n from app_private.ai_provider_verifications "
                    "where environment=%s"
                ),
                (e.f.environment,),
            ).fetchone()["n"]
            == 0
        )
        assert (
            e.db.execute(
                (
                    "select count(*) as n from app_private.request_receipts where "
                    "user_id=%s and operation='ai_config:VERIFY_PROVIDER'"
                ),
                (e.f.admin,),
            ).fetchone()["n"]
            == 0
        )
    finally:
        e.db.execute("drop trigger a61_bad_audit on app_private.audit_events")
        e.db.execute("drop function public.a61_bad_audit()")


def test_test_provider_cannot_execute_through_production_factory(e):
    from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest
    from app.agents.provider_runtime.resolver import AdapterFactory, ProviderResolver
    from app.agents.provider_runtime.worker import ProviderTestWorker

    class NeverCalled(AdapterFactory):
        def create(self, resolved):
            raise AssertionError("A TEST provider reached the real transport factory")

    permit = e.budget["permits"][0]
    request = ProbeRequest(
        probe_kind="PLAN",
        budget_policy_id=UUID(e.budget["id"]),
        permit_id=UUID(permit["id"]),
        reservation_units=1,
        deadline_seconds=30,
        reason="SYNTHETIC TEST",
    )
    job = e.f.service.mutate(
        e.f.admin, "QUEUE_TEST", uuid4(), request, identity=e.providers["GENERATION"]
    )
    w = ProviderTestWorker(
        e.database_factory(e.db, "tn_provider_admin_worker"),
        ProviderResolver(e.f.keys, e.f.trust, factory=NeverCalled()),
        e.f.environment,
        allow_live=True,
    )
    assert w.work_once(e.f.admin)["status"] == "FAILED"
    assert (
        e.db.execute(
            "select provider_calls from app_private.ai_admin_jobs where id=%s", (job["id"],)
        ).fetchone()["provider_calls"]
        == 0
    )


def test_legitimate_managed_test_job_through_pins_retrieval_and_worker(tmp_path, monkeypatch):
    import copy

    import provider_runtime_fixture
    from ai_fixture import request, setup_ai

    from app.agents.service import AIService
    from app.rag.indexes.runtime import ManagedAdmission

    db = Bridge()
    try:
        base = setup_ai(db, lambda db, role="tn_assessment": Database(db, role))
        f = fixture(db, tmp_path, lambda db, role: Database(db, role))
        e = setup(f, lambda db, role: Database(db, role))
        cfg = draft(e, skills=base.skills, subjects=[base.user], framework_id=base.framework)
        activate(e, cfg)
        chunk = db.execute(
            "select chunk_id from app_private.rag_chunk_embeddings where index_id=%s",
            (cfg.index["id"],),
        ).fetchone()["chunk_id"]
        plan = copy.deepcopy(provider_runtime_fixture.PLAN)
        plan["tasks"][0].update(skill_id=str(base.skills[0]), source_ids=[str(chunk)])
        monkeypatch.setattr(provider_runtime_fixture, "PLAN", plan)
        ai = AIService(Database(db, "tn_agents"), None, resolver=cfg.resolver, allow_test=True)
        cfg.resolver.admission = ManagedAdmission(ai.db, cfg.resolver, ai)
        before = db.execute(
            (
                "select to_jsonb(s) as row from "
                "app_private.assessment_skill_states s where assessment_id=%s "
                "order by skill_id"
            ),
            (base.assessment,),
        ).fetchall()
        job = ai.create(base.user, request(base, "PLAN"), uuid4())
        outcome = ai.work_once(base.user)
        assert outcome.status == "SUCCEEDED", outcome
        stored = db.execute(
            "select provider_execution_pins,result_ref from app_private.ai_runs where id=%s",
            (job.id,),
        ).fetchone()
        assert stored["provider_execution_pins"]["operation"]["id"] == str(cfg.id)
        assert stored["result_ref"]["type"] == "PLAN_DRAFT"
        after = db.execute(
            (
                "select to_jsonb(s) as row from "
                "app_private.assessment_skill_states s where assessment_id=%s "
                "order by skill_id"
            ),
            (base.assessment,),
        ).fetchall()
        assert before == after
        assert (
            db.execute(
                (
                    "select count(*) as n from app_private.ai_runtime_calls where "
                    "ai_run_id=%s and status='FINISHED'"
                ),
                (job.id,),
            ).fetchone()["n"]
            >= 2
        )
    finally:
        db.close()


def test_auth_retirement_preserves_history_but_not_new_execution(e):
    from app.agents.provider_configuration.contracts import ImpactMutation
    from app.agents.service import AIError, AIService
    from app.core.database import DatabaseUnavailable

    cfg = draft(e)
    activate(e, cfg)
    pid = e.providers["GENERATION"]
    impact = e.f.service.impact(e.f.admin, "RETIRE", pid)
    e.f.service.mutate(
        e.f.admin,
        "RETIRE_PROVIDER",
        uuid4(),
        ImpactMutation(
            confirmation_token=impact["confirmation_token"],
            acknowledged_maximum=impact["counts"]["total"],
            reason="SYNTHETIC retirement",
        ),
        identity=pid,
        if_match=impact["etag"],
    )
    ai = AIService(
        e.database_factory(e.db, "tn_agents"), None, resolver=cfg.resolver, allow_test=True
    )
    with ai.db.transaction(e.f.admin, read_only=True) as c:
        row, _ = ai.policy(c, historical=True)
    assert str(row["id"]) == str(cfg.id)
    with pytest.raises(DatabaseUnavailable) as denied:
        with ai.db.transaction(e.f.admin, read_only=True) as c:
            ai.policy(c)
    assert denied.value.__cause__.sqlstate == "23514"
    assert not e.f.service.read(e.f.admin, "config_readiness", cfg.id)["ready_for_new_work"]
    # Integrity/policy withdrawal still invalidates saved-content usability.
    e.f.command("REVOKE_SECURITY", {"id": e.security["id"]})
    with pytest.raises(AIError):
        with ai.db.transaction(e.f.admin, read_only=True) as c:
            ai.policy(c, historical=True)

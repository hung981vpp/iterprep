"""Real local schema/RLS, synthetic adapters only. No live compatibility claim."""

import json
from uuid import UUID, uuid4

import psycopg
import pytest
from pg_support import Database
from provider_configuration_fixture import CANARY
from provider_runtime_fixture import queued, worker
from test_ai_rag import env as env
from test_provider_configuration import bridge as bridge
from test_provider_configuration import f as f


@pytest.mark.parametrize(
    "protocol,kind",
    [
        ("XINGCHI_RESPONSES_V1", "PLAN"),
        ("OPENAI_RESPONSES_V1", "GENERATE"),
        ("OPENAI_CHAT_COMPLETIONS_V1", "PLAN"),
        ("OPENAI_EMBEDDINGS_V1", "EMBEDDING_SINGLE"),
        ("OPENAI_EMBEDDINGS_V1", "EMBEDDING_BATCH"),
    ],
)
def test_exact_ports_probe_lifecycle_no_operational_verification(f, protocol, kind):
    pid, _, permit, identity = queued(f, protocol, kind)
    w, factory = worker(f, lambda db, role: Database(db, role))
    result = w.work_once(f.admin)
    assert result == {
        "id": str(identity),
        "status": "FAILED",
        "result_code": "synthetic_contract_only",
    }
    assert len(factory.calls) == 1 and factory.calls[0][0] == pid
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["attempt_count"] == 1 and row["provider_calls"] == 1 and row["usage_known"]
    assert row["result_report"]["evidence_class"] == "SYNTHETIC_CONTRACT"
    assert f.service.read(f.admin, "provider", pid)["provider"]["state"] == "DRAFT"
    assert w.work_once(f.admin) is None
    assert CANARY not in json.dumps(row["result_report"])
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
            (identity,),
        ).fetchone()["n"]
        == 1
    )
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where permit_id=%s", (permit,)
        ).fetchone()["n"]
        == 1
    )


@pytest.mark.parametrize(
    "withdrawal", ["provider", "credential", "security", "budget", "locked", "role"]
)
def test_withdrawal_before_claim_causes_zero_calls(f, withdrawal):
    pid, budget, _, identity = queued(f)
    if withdrawal == "provider":
        f.db.execute(
            "update app_private.ai_provider_versions set state='RETIRED' where id=%s", (pid,)
        )
    elif withdrawal == "credential":
        f.db.execute(
            "update app_private.ai_provider_credentials set state='REVOKED' "
            "where id=(select credential_id from app_private.ai_provider_versions where id=%s)",
            (pid,),
        )
    elif withdrawal == "security":
        f.command("REVOKE_SECURITY", {"id": f.security["id"]})
    elif withdrawal == "budget":
        f.command("REVOKE_BUDGET", {"id": budget["id"]})
    elif withdrawal == "locked":
        f.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (f.admin,))
    else:
        f.db.execute(
            "delete from app_private.user_roles where user_id=%s and role_code='admin'", (f.admin,)
        )
    w, factory = worker(f, lambda db, role: Database(db, role))
    assert w.work_once(f.admin) is None
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["status"] == "FAILED" and row["provider_calls"] == 0 and factory.calls == []
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
            (identity,),
        ).fetchone()["n"]
        == 0
    )


@pytest.mark.parametrize("material", ["trust", "kek"])
def test_invalid_key_material_rolls_back_authorization_before_provider(f, material, caplog):
    _, _, _, identity = queued(f)
    if material == "trust":
        path = f.path / "trust.json"
        data = json.loads(path.read_text())
        data["test-signing"]["state"] = "REVOKED"
        path.write_text(json.dumps(data))
    else:
        (f.path / "kek.json").unlink()
    w, factory = worker(f, lambda db, role: Database(db, role))
    result = w.work_once(f.admin)
    assert result["result_code"] == "key_unavailable"
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["provider_calls"] == 0 and factory.calls == []
    assert CANARY not in caplog.text
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
            (identity,),
        ).fetchone()["n"]
        == 0
    )


def test_missing_or_incompatible_unit_definition_cannot_execute(f):
    from provider_configuration_fixture import allow_probe
    from provider_review_fixture import create, request

    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    identity = f.service.mutate(
        f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid
    )["id"]
    w, factory = worker(f, lambda db, role: Database(db, role))
    assert w.work_once(f.admin) is None
    assert factory.calls == []
    assert (
        f.db.execute(
            "select provider_calls from app_private.ai_admin_jobs where id=%s", (identity,)
        ).fetchone()["provider_calls"]
        == 0
    )


def test_recovery_before_authorization_and_no_retry_after_unknown_call(f):
    from app.agents.provider_configuration.crypto import ControlError

    _, _, _, identity = queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    old = w.claim(f.admin)
    f.db.execute(
        "update app_private.ai_admin_jobs "
        "set lease_until=clock_timestamp()-interval '1 second' "
        "where id=%s",
        (identity,),
    )
    current = w.claim(f.admin)
    assert current["lease_token"] != old["lease_token"] and current["attempt_count"] == 2
    with pytest.raises(ControlError, match="stale_provider_lease"):
        w.authorize(f.admin, old)
    w.authorize(f.admin, current)  # Crash after committed authorization; actual invocation unknown.
    f.db.execute(
        "update app_private.ai_admin_jobs "
        "set lease_until=clock_timestamp()-interval '1 second' "
        "where id=%s",
        (identity,),
    )
    assert w.maintain() == 1
    assert w.work_once(f.admin) is None and factory.calls == []
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert (
        row["result_code"] == "outcome_unknown"
        and row["provider_calls"] == 1
        and not row["usage_known"]
    )
    with pytest.raises(ControlError, match="stale_provider_lease"):
        w.authorize(f.admin, current)


def test_provider_worker_has_no_arbitrary_table_or_credential_access(f):
    from app.agents.provider_configuration.crypto import ControlError

    _, _, _, _ = queued(f)
    w, _ = worker(f, lambda db, role: Database(db, role))
    with pytest.raises(ControlError):
        with w.transaction(f.admin) as c:
            c.execute("select ciphertext from app_private.ai_provider_credentials")
    with pytest.raises(ControlError):
        with w.transaction(f.admin) as c:
            c.execute("select request_data from app_private.ai_runs")
    with f.service.transaction(f.admin, write=True) as c:
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            c.execute("select app_private.ai_provider_worker('OWNERS','{}')")
            # No ops grant; transaction abort is expected below.


@pytest.mark.parametrize("failure", ["timeout", "rate_limit", "missing_usage"])
def test_provider_failures_are_bounded_without_retry_or_fabricated_usage(f, failure):
    from provider_runtime_fixture import SyntheticFactory

    from app.agents.provider import ProviderError

    _, _, _, identity = queued(f)
    factory = SyntheticFactory(
        missing_usage=failure == "missing_usage",
        error=None if failure == "missing_usage" else ProviderError("provider_" + failure, True),
    )
    w, _ = worker(f, lambda db, role: Database(db, role), factory=factory)
    result = w.work_once(f.admin)
    assert len(factory.calls) == 1 and w.work_once(f.admin) is None
    assert result["status"] == "FAILED"
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["provider_calls"] == 1 and not row["usage_known"]
    assert row["reserved_units"] == 1 and row["result_report"]["usage"].get("usage_known") is False


def test_revocation_during_external_call_and_immutable_history_after_finish(f):
    from provider_runtime_fixture import SyntheticFactory

    pid, _, _, identity = queued(f)
    factory = SyntheticFactory(
        hook=lambda: f.db.execute(
            "update app_private.ai_provider_versions set state='RETIRED' where id=%s", (pid,)
        )
    )
    w, _ = worker(f, lambda db, role: Database(db, role), factory=factory)
    assert w.work_once(f.admin)["result_code"] == "provider_unavailable"
    assert len(factory.calls) == 1

    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.ai_admin_jobs set result_report='{}' where id=%s", (identity,)
        )
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.ai_runtime_calls set provider_id=%s where admin_job_id=%s",
            (uuid4(), identity),
        )


def test_current_guard_replacement_never_rewrites_pinned_refs(f):
    from provider_runtime_fixture import SyntheticFactory

    _, _, _, identity = queued(f)
    before = f.db.execute(
        "select pins from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()["pins"]

    def replace():
        policy = {**f.security, "id": str(uuid4()), "version": 2}
        f.command("REGISTER_SECURITY", f.signed(policy))
        f.command("HEAD_SECURITY", {"id": policy["id"]})

    w, _ = worker(f, lambda db, role: Database(db, role), factory=SyntheticFactory(hook=replace))
    assert w.work_once(f.admin)["result_code"] == "synthetic_contract_only"
    assert (
        f.db.execute(
            "select pins from app_private.ai_admin_jobs where id=%s", (identity,)
        ).fetchone()["pins"]
        == before
    )


def test_no_cost_flag_blocks_production_factory_without_claim(f):
    from app.agents.provider_runtime.resolver import ProviderResolver
    from app.agents.provider_runtime.worker import ProviderTestWorker

    _, _, _, identity = queued(f)
    w = ProviderTestWorker(
        Database(f.db, "tn_provider_admin_worker"), ProviderResolver(f.keys, f.trust), f.environment
    )
    assert w.work_once(f.admin)["result_code"] == "execution_not_authorized"
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["status"] == "QUEUED" and row["attempt_count"] == row["provider_calls"] == 0


def test_cancel_running_and_successful_receipt_replay_do_not_reexecute(f):
    from provider_review_fixture import request

    from app.agents.provider_configuration.contracts import Reason
    from app.agents.provider_configuration.crypto import ControlError

    pid, budget, permit, _ = queued(f)
    body, key = request(budget, permit, seconds=30), uuid4()
    response = f.service.mutate(f.admin, "QUEUE_TEST", key, body, identity=pid)
    w, _ = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    f.service.mutate(
        f.admin,
        "CANCEL_TEST",
        uuid4(),
        Reason(reason="Synthetic cancel"),
        identity=UUID(claimed["id"]),
    )
    with pytest.raises(ControlError, match="stale_provider_lease"):
        w.authorize(f.admin, claimed)
    assert f.service.mutate(f.admin, "QUEUE_TEST", key, body, identity=pid) == response


def test_existing_agent_graph_and_ability_state_unchanged_with_injected_resolver(env):
    from ai_fixture import chunks, question, request, source

    from app.agents.provider_configuration.crypto import Keyrings
    from app.agents.provider_configuration.policies import PolicyTrust
    from app.agents.provider_runtime.resolver import ProviderResolver

    e = env
    source(e)
    e.provider.outputs = [question(e, chunks(e))]
    e.ai.resolver = ProviderResolver(
        Keyrings(""), PolicyTrust("", "unconfigured"), legacy=e.provider
    )
    before = e.db.execute(
        "select * from app_private.assessment_skill_states order by skill_id"
    ).fetchall()
    job = e.ai.create(e.user, request(e), uuid4())
    result = e.ai.work_once(e.user)
    assert result.status == "SUCCEEDED" and result.result["practice_ready"] is False
    row = e.db.execute("select * from app_private.ai_runs where id=%s", (job.id,)).fetchone()
    assert row["provider_execution_pins"] is None and row["generation_provider_id"] is None
    assert (
        e.db.execute("select count(*) as n from app_private.ai_runtime_calls").fetchone()["n"] == 0
    )
    assert (
        e.db.execute(
            "select * from app_private.assessment_skill_states order by skill_id"
        ).fetchall()
        == before
    )
    assert e.ai.create(e.user, request(e), uuid4()).status == "QUEUED"


@pytest.mark.parametrize("missing", [True, False])
def test_missing_or_wrong_schema_pin_cannot_be_inferred_or_executed(f, missing):
    from provider_configuration_fixture import allow_probe
    from provider_review_fixture import queue_payload, sql_queue
    from provider_runtime_fixture import candidate
    from psycopg.types.json import Jsonb

    from app.agents.provider_runtime.contracts import PROBE_UNIT

    pid = candidate(f)
    budget, permit = allow_probe(
        f,
        pid,
        budget_overrides={"unit_definition_id": PROBE_UNIT},
        permit_overrides={"unit_definition_id": PROBE_UNIT},
    )
    payload = queue_payload(f, pid, budget, permit)
    if missing:
        result = sql_queue(f, payload)  # Historical A2 intent, no schema backfill.
    else:
        payload["probe_schema_sha256"] = "f" * 64
        payload["probe_kind"] = "PLAN"
        with f.service.transaction(f.admin, write=True) as c:
            result = c.execute(
                "select app_private.ai_queue_provider_test(%s) as r", (Jsonb(payload),)
            ).fetchone()["r"]
    w, factory = worker(f, lambda db, role: Database(db, role))
    outcome = w.work_once(f.admin)
    if missing:
        assert outcome is None
    else:
        assert outcome["status"] == "FAILED"
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (result["id"],)
    ).fetchone()
    assert row["provider_calls"] == 0 and factory.calls == []
    assert row["probe_schema_sha256"] == (None if missing else "f" * 64)


def test_wrong_owner_cannot_resolve_another_actors_lease(f):
    from app.agents.provider_configuration.crypto import ControlError

    _, _, _, identity = queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    with pytest.raises(ControlError, match="stale_provider_lease"):
        w.authorize(uuid4(), claimed)
    assert factory.calls == []
    assert (
        f.db.execute(
            "select provider_calls from app_private.ai_admin_jobs where id=%s", (identity,)
        ).fetchone()["provider_calls"]
        == 0
    )


def test_bounded_cleanup_skips_healthy_prefix_without_starving_invalid_job(f):
    from provider_review_fixture import queue_payload, sql_queue

    pid, budget, permit, healthy = queued(f)
    invalid = sql_queue(f, queue_payload(f, pid, budget, permit))
    w, factory = worker(f, lambda db, role: Database(db, role))
    assert w.maintain(1) == 1
    assert (
        f.db.execute(
            "select status from app_private.ai_admin_jobs where id=%s", (healthy,)
        ).fetchone()["status"]
        == "QUEUED"
    )
    assert (
        f.db.execute(
            "select result_code from app_private.ai_admin_jobs where id=%s", (invalid["id"],)
        ).fetchone()["result_code"]
        == "pins_mismatch"
    )
    assert factory.calls == []


@pytest.mark.parametrize("stage", ["before_claim", "before_authorize", "before_finalize"])
def test_tighter_budget_head_rejects_original_deadline_without_repinning(f, stage):
    from provider_review_fixture import replace_budget
    from provider_runtime_fixture import SyntheticFactory

    from app.agents.provider_configuration.crypto import ControlError

    _, budget, _, identity = queued(f)
    original = f.db.execute(
        "select pins,deadline_at from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()

    def tighten():
        replace_budget(f, budget, deadline_seconds=1)

    w, factory = worker(
        f,
        lambda db, role: Database(db, role),
        factory=SyntheticFactory(hook=tighten if stage == "before_finalize" else None),
    )
    if stage == "before_claim":
        tighten()
        assert w.work_once(f.admin) is None
    elif stage == "before_authorize":
        claimed = w.claim(f.admin)
        tighten()
        with pytest.raises(ControlError, match="provider_execution_unavailable"):
            w.authorize(f.admin, claimed)
        assert w.maintain() == 1
    else:
        assert w.work_once(f.admin)["result_code"] == "budget_unavailable"
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    assert row["status"] == "FAILED" and row["result_code"] == "budget_unavailable"
    assert row["pins"] == original["pins"] and row["deadline_at"] == original["deadline_at"]
    assert len(factory.calls) == row["provider_calls"] == (1 if stage == "before_finalize" else 0)
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s",
            (identity,),
        ).fetchone()["n"]
        == row["provider_calls"]
    )


@pytest.mark.parametrize("guard", ["pinned", "admission", "current"])
def test_resolver_independently_rejects_tightened_signed_budget_context(f, guard):
    from provider_review_fixture import replace_budget

    from app.agents.provider_configuration.crypto import ControlError

    _, budget, _, _ = queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    resolved = w.authorize(f.admin, claimed)
    with w.transaction(f.admin) as c:
        context = w.command(c, "INSPECT", w.identity(claimed) | {"call_id": str(resolved.call_id)})
    tighter = replace_budget(f, budget, deadline_seconds=1)
    # Frozen DB time/context: no sleeps or dependency on remaining wall-clock duration.
    row = f.db.execute(
        "select * from app_private.ai_budget_policies where id=%s", (tighter["id"],)
    ).fetchone()
    context["budgets"].append(row)
    # Pure resolver snapshots exercise each applicable position without changing DB history.
    if guard != "current":
        from app.agents.provider_runtime.resolver import reference

        key, pin = (
            ("budget_id", "budget") if guard == "pinned" else ("guard_budget_id", "budget_guard")
        )
        context["job"][key] = row["id"]
        context["job"]["pins"][pin] = reference(row)
        if guard == "pinned":
            context["call"]["budget_id"] = row["id"]
    with pytest.raises(ControlError, match="provider_budget_deadline_incompatible"):
        w.resolver.resolve_probe(context)
    assert factory.calls == []


def probe_result(claimed):
    return {
        "outcome": "synthetic_contract_only",
        "evidence_class": "SYNTHETIC_CONTRACT",
        "contract": "iterprep-provider-probe-v1:" + claimed["probe_kind"],
        "schema_sha256": claimed["probe_schema_sha256"],
        "usage": {"usage_known": False},
        "request_id": None,
    }


@pytest.mark.parametrize(
    "case",
    [
        "before_authorize",
        "missing_call",
        "wrong_call",
        "wrong_actor",
        "wrong_environment",
        "wrong_job",
        "stale_lease",
        "expired_lease",
        "terminal",
    ],
)
def test_direct_inspect_requires_exact_authorized_call(f, case):
    from app.agents.provider_configuration.crypto import ControlError

    _, _, _, identity = queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    actor = f.admin
    payload = w.identity(claimed) | {"call_id": str(uuid4())}
    if case != "before_authorize":
        resolved = w.authorize(f.admin, claimed)
        payload["call_id"] = str(resolved.call_id)
        if case == "missing_call":
            payload.pop("call_id")
        elif case == "wrong_call":
            payload["call_id"] = str(uuid4())
        elif case == "wrong_actor":
            actor = uuid4()
        elif case == "wrong_environment":
            payload["environment"] = "another-isolated-environment"
        elif case == "wrong_job":
            payload["id"] = str(uuid4())
        elif case == "stale_lease":
            payload["lease_token"] = str(uuid4())
        elif case == "expired_lease":
            f.db.execute(
                "update app_private.ai_admin_jobs "
                "set lease_until=clock_timestamp()-interval '1 second' "
                "where id=%s",
                (identity,),
            )
        elif case == "terminal":
            w.finish(f.admin, claimed, probe_result(claimed), call_id=resolved.call_id)
    before = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    with pytest.raises(ControlError, match="stale_provider_lease"):
        with w.transaction(actor) as c:
            w.command(c, "INSPECT", payload)
    assert (
        f.db.execute("select * from app_private.ai_admin_jobs where id=%s", (identity,)).fetchone()
        == before
    )
    assert factory.calls == []


def test_worker_cannot_inspect_or_finish_success_before_authorization(f, monkeypatch):
    from app.agents.provider_configuration.crypto import ControlError

    _, _, _, identity = queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    decrypt_calls = []
    monkeypatch.setattr(f.keys, "decrypt", lambda *args: decrypt_calls.append(args))
    with pytest.raises(ControlError, match="stale_provider_lease"):
        w.finish(f.admin, claimed, probe_result(claimed), call_id=uuid4())
    assert decrypt_calls == [] and factory.calls == []
    row = f.db.execute(
        "select status,provider_calls,result_report from app_private.ai_admin_jobs where id=%s",
        (identity,),
    ).fetchone()
    assert row == {"status": "RUNNING", "provider_calls": 0, "result_report": None}


def test_inspect_returns_only_exact_authorized_call_and_finalization_remains_immutable(f):
    from app.agents.provider_configuration.crypto import ControlError

    _, _, _, identity = queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    resolved = w.authorize(f.admin, claimed)
    with w.transaction(f.admin) as c:
        context = w.command(c, "INSPECT", w.identity(claimed) | {"call_id": str(resolved.call_id)})
    assert context["call"]["id"] == str(resolved.call_id)
    assert context["call"]["admin_job_id"] == str(identity)
    assert w.resolver.resolve_probe(context).call_id == resolved.call_id
    result = probe_result(claimed)
    assert w.finish(f.admin, claimed, result, call_id=resolved.call_id)["status"] == "FAILED"
    with pytest.raises(ControlError, match="stale_provider_lease"):
        w.finish(f.admin, claimed, result, call_id=resolved.call_id)
    assert factory.calls == []


@pytest.mark.parametrize(
    "field",
    [
        "admin_job_id",
        "actor_id",
        "environment",
        "lease_token",
        "provider_id",
        "security_id",
        "budget_id",
        "missing",
    ],
)
def test_resolver_rejects_missing_or_mismatched_authorized_call_context(f, field):
    from app.agents.provider_configuration.crypto import ControlError

    queued(f)
    w, factory = worker(f, lambda db, role: Database(db, role))
    claimed = w.claim(f.admin)
    resolved = w.authorize(f.admin, claimed)
    with w.transaction(f.admin) as c:
        context = w.command(c, "INSPECT", w.identity(claimed) | {"call_id": str(resolved.call_id)})
    if field == "missing":
        context["call"] = None
    else:
        context["call"][field] = str(uuid4())
    with pytest.raises(ControlError, match="provider_call_mismatch"):
        w.resolver.resolve_probe(context)
    assert factory.calls == []


def test_tighter_compatible_budget_never_extends_original_execution_permission(f):
    from provider_review_fixture import replace_budget

    _, budget, _, identity = queued(f, seconds=10)
    before = f.db.execute(
        "select pins,deadline_at from app_private.ai_admin_jobs where id=%s", (identity,)
    ).fetchone()
    replace_budget(f, budget, deadline_seconds=20)
    w, factory = worker(f, lambda db, role: Database(db, role))
    assert w.work_once(f.admin)["result_code"] == "synthetic_contract_only"
    assert len(factory.calls) == 1
    assert all(0 < r.budget.timeout_seconds <= 10 for r in factory.resolved)
    assert (
        f.db.execute(
            "select pins,deadline_at from app_private.ai_admin_jobs where id=%s", (identity,)
        ).fetchone()
        == before
    )

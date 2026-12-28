"""A2 review regressions run against real migrations/RLS with synthetic-only inputs."""

import copy
import json
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import psycopg
import pytest
from provider_configuration_fixture import CANARY, allow_probe
from provider_review_fixture import (
    create,
    draft_config,
    historical_provider,
    queue_payload,
    replace_budget,
    request,
    rollback,
    sql_queue,
)
from test_provider_configuration import bridge as bridge
from test_provider_configuration import f as f

from app.agents.provider_configuration.contracts import Reason
from app.agents.provider_configuration.crypto import ControlError
from app.agents.provider_configuration.policies import BudgetDocument


def test_permit_call_reservation_is_cumulative_and_receipt_replays(f):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid, max_calls=1)
    body = request(budget, permit)
    key = uuid4()
    first = f.service.mutate(f.admin, "QUEUE_TEST", key, body, identity=pid)
    assert f.service.mutate(f.admin, "QUEUE_TEST", key, body, identity=pid) == first
    with pytest.raises(ControlError, match="admin_test_quota_exceeded"):
        f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), body, identity=pid)
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where permit_id=%s", (permit,)
        ).fetchone()["n"]
        == 1
    )


def test_terminal_cancellation_does_not_refund_units(f):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid, permit_overrides={"max_units": 2})
    job = f.service.mutate(
        f.admin, "QUEUE_TEST", uuid4(), request(budget, permit, units=2), identity=pid
    )
    f.service.mutate(
        f.admin, "CANCEL_TEST", uuid4(), Reason(reason="Synthetic cancel"), identity=UUID(job["id"])
    )
    with pytest.raises(ControlError, match="admin_test_quota_exceeded"):
        f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid)


def test_policy_replacement_cannot_reset_same_permit(f):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid, max_calls=1)
    f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid)
    updated = replace_budget(f, budget)
    for b in (budget, updated):
        with pytest.raises(ControlError, match="admin_test_quota_exceeded"):
            f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(b, permit), identity=pid)


@pytest.mark.parametrize("change", ["limit", "alias", "fingerprint", "actor", "unit_definition"])
def test_grant_identity_cannot_be_rewritten_in_new_policy(f, change):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    updated = copy.deepcopy(budget)
    updated["id"] = str(uuid4())
    updated["version"] = 2
    grant = updated["permits"][0]
    if change == "limit":
        grant["max_calls"] += 1
    elif change == "alias":
        grant["id"] = str(uuid4())
    elif change == "fingerprint":
        grant["candidate_sha256"] = "f" * 64
    elif change == "actor":
        grant["actor_scope"]["actor_ids"] = [str(uuid4())]
    else:
        updated["unit_definition_id"] = "different-units"
        grant["unit_definition_id"] = "different-units"
    with pytest.raises(psycopg.Error):
        f.command("REGISTER_BUDGET", f.signed(updated))


@pytest.mark.parametrize("change", ["candidate_sha256", "model", "purpose", "actor_scope"])
def test_scoped_permit_rejected_by_service_and_sql(f, change):
    pid = UUID(create(f)["id"])
    overrides = {
        "candidate_sha256": "f" * 64,
        "model": "different-model",
        "purpose": "EMBEDDING",
        "actor_scope": {"kind": "ADMIN_ALLOWLIST_V1", "actor_ids": [str(uuid4())]},
    }
    budget, permit = allow_probe(f, pid, permit_overrides={change: overrides[change]})
    with pytest.raises(ControlError, match="live_permit_scope_mismatch"):
        f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid)
    with pytest.raises(ControlError):
        sql_queue(f, queue_payload(f, pid, budget, permit))


def test_environment_and_evidence_class_cannot_be_forged(f):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    for change in [{"environment": "other"}, {"evidence_class": "SYNTHETIC_CONTRACT"}]:
        changed = copy.deepcopy(budget)
        changed["permits"][0].update(change)
        with pytest.raises(ValueError):
            BudgetDocument.model_validate_json(json.dumps(changed))


@pytest.mark.parametrize("missing", [True, False], ids=["missing", "explicit-null"])
def test_direct_sql_rejects_null_deadline_seconds_without_reservation(f, missing):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    payload = queue_payload(f, pid, budget, permit)
    if missing:
        del payload["deadline_seconds"]
    else:
        payload["deadline_seconds"] = None

    def reservations():
        return f.db.execute(
            "select count(*) as jobs,coalesce(sum(reserved_units),0)::bigint as units "
            "from app_private.ai_admin_jobs where permit_id=%s",
            (permit,),
        ).fetchone()

    before = reservations()
    assert before["jobs"] == 0 and before["units"] == 0
    with pytest.raises(ControlError, match="configuration_not_eligible"):
        sql_queue(f, payload)
    assert reservations() == before


@pytest.mark.parametrize(
    "target", ["pinned_security", "current_security", "pinned_budget", "current_budget", "permit"]
)
def test_exact_deadline_boundary_service_and_database(f, target, monkeypatch):
    # Expiry remains >=60 seconds in the future; cases are exactly at expiry and
    # 1 microsecond after, never sleeps/races against the machine wall clock.
    pid = UUID(create(f)["id"])
    now = f.db.execute(
        "select floor(extract(epoch from clock_timestamp()))::bigint as t"
    ).fetchone()["t"]
    expiry = int(now) + 90
    if target in ("pinned_security", "current_security"):
        policy = {**f.security, "id": str(uuid4()), "version": 2, "valid_until": expiry}
        signed = f.signed(policy)
        f.command("REGISTER_SECURITY", signed)
        f.command("HEAD_SECURITY", {"id": policy["id"]})
        if target == "pinned_security":
            # Create another candidate pinned to the newly signed revision.
            from app.agents.provider_configuration.contracts import ProviderDraft

            body = {
                **f.body,
                "provider_key": str(uuid4()),
                "security_policy_ref": {
                    "id": policy["id"],
                    "version": 2,
                    "sha256": signed["sha256"],
                    "environment": f.environment,
                },
            }
            pid = UUID(
                f.service.mutate(
                    f.admin,
                    "CREATE_PROVIDER",
                    uuid4(),
                    ProviderDraft.model_validate_json(json.dumps(body)),
                )["id"]
            )
            newer = {**policy, "id": str(uuid4()), "version": 3, "valid_until": int(now) + 3600}
            f.command("REGISTER_SECURITY", f.signed(newer))
            f.command("HEAD_SECURITY", {"id": newer["id"]})
    budget_overrides = {"deadline_seconds": 300}
    permit_overrides = {}
    if target == "pinned_budget":
        budget_overrides["valid_until"] = expiry
    if target == "permit":
        permit_overrides["expires_at"] = expiry
    budget, permit = allow_probe(
        f, pid, budget_overrides=budget_overrides, permit_overrides=permit_overrides
    )
    if target in ("pinned_budget", "current_budget"):
        replace_budget(
            f, budget, valid_until=expiry if target == "current_budget" else int(now) + 3600
        )
    deadline = datetime.fromtimestamp(expiry, UTC)
    payload = queue_payload(f, pid, budget, permit, seconds=300, deadline=deadline)
    # Read-only validation under runtime role: exact equality is covered.
    from psycopg.types.json import Jsonb

    with f.service.transaction(f.admin, write=True) as c:
        assert c.execute(
            "select app_private.ai_validate_test_admission(%s) as ok", (Jsonb(payload),)
        ).fetchone()["ok"]
    after = deadline + timedelta(microseconds=1)
    payload["deadline_at"] = after.isoformat()
    with pytest.raises(ControlError):
        sql_queue(f, payload)

    def proposed(c, seconds):
        observed = c.execute("select clock_timestamp() as t").fetchone()["t"]
        observed = (
            observed
            if isinstance(observed, datetime)
            else datetime.fromisoformat(observed.replace("Z", "+00:00"))
        )
        return observed, after

    monkeypatch.setattr(f.service, "proposed_deadline", proposed)
    with pytest.raises(ControlError, match="deadline_not_covered"):
        f.service.mutate(
            f.admin, "QUEUE_TEST", uuid4(), request(budget, permit, seconds=300), identity=pid
        )


def test_audit_refs_epochs_and_free_text_redaction(f):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    job = f.service.mutate(
        f.admin, "QUEUE_TEST", uuid4(), request(budget, permit, reason=CANARY), identity=pid
    )
    audit = f.db.execute(
        "select details from app_private.audit_events where entity_id=%s "
        "and action='ai_configuration_queue_test'",
        (job["id"],),
    ).fetchone()["details"]
    assert audit["reason_code"] == "PROVIDER_TEST_ADMITTED" and CANARY not in json.dumps(audit)
    assert audit["before"] is None and audit["after"]["permit_id"] == str(permit)
    assert (
        audit["after"]["provider_config_sha256"]
        == f.service.read(f.admin, "provider", pid)["provider"]["config_fingerprint"]
    )
    assert audit["epochs_after"]["catalog_epoch"] > audit["epochs_before"]["catalog_epoch"]
    assert "request_hash" not in audit and "request_data" not in audit


def test_rollback_uses_source_identity_and_keeps_history(f):
    pid, cid = historical_provider(f)
    source = draft_config(f, pid)
    before = f.db.execute(
        "select * from app_private.operation_configs where id=%s", (source,)
    ).fetchone()
    result = rollback(f, source)
    assert (
        result["id"] != str(source)
        and result["source_config_id"] == str(source)
        and result["status"] == "DRAFT"
    )
    after = f.db.execute(
        "select * from app_private.operation_configs where id=%s", (result["id"],)
    ).fetchone()
    assert (
        str(after["ai_source_config_id"]) == str(source) and after["settings"] == before["settings"]
    )
    assert (
        f.db.execute(
            "select * from app_private.operation_configs where id=%s", (source,)
        ).fetchone()
        == before
    )
    audit = f.db.execute(
        "select details from app_private.audit_events where entity_id=%s "
        "and action='ai_configuration_rollback_config'",
        (result["id"],),
    ).fetchone()["details"]
    assert audit["source"]["id"] == str(source) and audit["after"]["id"] == result["id"]
    assert audit["source"]["fingerprint"] == audit["after"]["fingerprint"]
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.operation_configs set status='ACTIVE' where id=%s", (result["id"],)
        )


@pytest.mark.parametrize(
    "withdraw", ["credential", "provider", "pinned_security", "current_security", "destination"]
)
def test_rollback_rechecks_historical_references_and_current_guard(f, withdraw):
    pid, cid = historical_provider(f)
    source = draft_config(f, pid)
    if withdraw == "credential":
        f.db.execute(
            "update app_private.ai_provider_credentials set state='REVOKED' where id=%s", (cid,)
        )
    elif withdraw == "provider":
        f.db.execute(
            "update app_private.ai_provider_versions set state='RETIRED' where id=%s", (pid,)
        )
    elif withdraw == "pinned_security":
        f.command("REVOKE_SECURITY", {"id": f.security["id"]})
    else:
        policy = {**f.security, "id": str(uuid4()), "version": 2}
        if withdraw == "destination":
            policy["allowed_base_urls"] = ["https://different.example/v1"]
        f.command("REGISTER_SECURITY", f.signed(policy))
        f.command("HEAD_SECURITY", {"id": policy["id"]})
        if withdraw == "current_security":
            f.command("REVOKE_SECURITY", {"id": policy["id"]})
    count = f.db.execute("select count(*) as n from app_private.operation_configs").fetchone()["n"]
    with pytest.raises(ControlError):
        rollback(f, source)
    assert (
        f.db.execute("select count(*) as n from app_private.operation_configs").fetchone()["n"]
        == count
    )


@pytest.mark.parametrize(
    "target", ["pinned_security", "current_security", "pinned_budget", "current_budget", "permit"]
)
@pytest.mark.parametrize("state", ["expired", "revoked"])
def test_expired_and_revoked_policies_are_not_admitted(f, target, state):
    from psycopg.types.json import Jsonb

    from app.agents.provider_configuration.crypto import canonical, sha
    from app.agents.provider_configuration.service import ref

    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    now = int(
        f.db.execute("select floor(extract(epoch from clock_timestamp()))::bigint as t").fetchone()[
            "t"
        ]
    )
    if target == "permit":
        if state == "revoked":
            f.command("REVOKE_BUDGET", {"id": budget["id"]})
        else:
            # A distinct, already-expired historical grant; never rewrite an authorization.
            b = copy.deepcopy(budget)
            b["id"] = str(uuid4())
            b["version"] = 2
            b["permits"][0].update(
                id=str(uuid4()),
                authorization_ref="SYNTHETIC_EXPIRED_" + uuid4().hex,
                valid_from=now - 1000,
                expires_at=now - 500,
            )
            f.command("REGISTER_BUDGET", f.signed(b))
            f.command("HEAD_BUDGET", {"id": b["id"]})
            budget = b
            permit = UUID(b["permits"][0]["id"])
    elif state == "revoked":
        f.command(
            "REVOKE_SECURITY" if target.endswith("security") else "REVOKE_BUDGET",
            {"id": f.security["id"] if target.endswith("security") else budget["id"]},
        )
    else:
        security = target.endswith("security")
        document = copy.deepcopy(f.security if security else budget)
        document.update(id=str(uuid4()), version=2, valid_from=now - 1000, valid_until=now - 500)
        signed = f.signed(document)
        table = "ai_security_policies" if security else "ai_budget_policies"
        # Trusted root fixture models a previously valid policy after its expiry.
        # Runtime cannot mutate immutable policy payloads or choose a test clock.
        f.db.execute(
            f"""insert into app_private.{table}(id,policy_key,version,environment,document,body,
            sha256,signing_key_id,signature) values(%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            (
                UUID(document["id"]),
                UUID(document["policy_key"]),
                2,
                f.environment,
                signed["document"],
                Jsonb(document),
                signed["sha256"],
                signed["signing_key_id"],
                signed["signature"],
            ),
        )
        if target == "pinned_budget":
            budget = document
        elif target == "current_budget":
            f.db.execute(
                "update app_private.ai_operator_policy_heads set test_budget_id=%s "
                "where environment=%s",
                (UUID(document["id"]), f.environment),
            )
        elif target == "current_security":
            f.db.execute(
                "update app_private.ai_operator_policy_heads set security_id=%s "
                "where environment=%s",
                (UUID(document["id"]), f.environment),
            )
        else:
            row = f.db.execute(
                "select * from app_private.ai_provider_versions where id=%s", (pid,)
            ).fetchone()
            new_id = uuid4()
            config = {
                **row["config"],
                "id": str(new_id),
                "version": 2,
                "parent_id": str(pid),
                "security_policy_ref": {
                    "id": document["id"],
                    "version": 2,
                    "sha256": signed["sha256"],
                    "environment": f.environment,
                },
            }
            f.db.execute(
                """insert into app_private.ai_provider_versions(
                id,provider_key,version,environment,parent_id,purpose,
                credential_id,security_id,config,canonical_config,config_sha256,created_by)
                values(%s,%s,2,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                (
                    new_id,
                    row["provider_key"],
                    f.environment,
                    pid,
                    row["purpose"],
                    row["credential_id"],
                    UUID(document["id"]),
                    Jsonb(config),
                    canonical(config).decode(),
                    sha(config),
                    f.admin,
                ),
            )
            pid = new_id
    count = f.db.execute(
        "select count(*) as n from app_private.ai_admin_jobs where actor_id=%s", (f.admin,)
    ).fetchone()["n"]
    with pytest.raises(ControlError):
        f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid)
    # Build refs directly from immutable rows for the SQL boundary, including revoked ones.
    with f.service.transaction(f.admin, write=True) as c:
        candidate = f.service.provider(c, pid)
        heads = f.service.heads(c)
        pins = {}
        for label, identity, kind in [
            ("security", candidate["security_id"], "ai_security_policies"),
            ("security_guard", heads["security_id"], "ai_security_policies"),
            ("budget", UUID(budget["id"]), "ai_budget_policies"),
            ("budget_guard", heads["test_budget_id"], "ai_budget_policies"),
        ]:
            pins[label] = ref(
                c.execute(f"select * from app_private.{kind} where id=%s", (identity,)).fetchone()
            )
        _, deadline = f.service.proposed_deadline(c, 10)
        payload = dict(
            id=str(uuid4()),
            environment=f.environment,
            provider_id=str(pid),
            budget_id=budget["id"],
            permit_id=str(permit),
            reserved_units=1,
            deadline_seconds=10,
            deadline_at=deadline.isoformat(),
            request_hash="0" * 64,
            pins={
                **pins,
                "provider_id": str(pid),
                "provider_hash": candidate["config_sha256"],
                "credential_id": str(candidate["credential_id"]),
            },
        )
    with pytest.raises(ControlError):
        sql_queue(f, payload)
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where actor_id=%s", (f.admin,)
        ).fetchone()["n"]
        == count
    )


def test_operator_audit_refs_are_safe_and_atomic(f):
    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid)
    f.command("REVOKE_BUDGET", {"id": budget["id"]})
    row = f.db.execute(
        "select details from app_private.audit_events where entity_id=%s "
        "and action='ai_operator_command' "
        "order by created_at desc limit 1",
        (budget["id"],),
    ).fetchone()["details"]
    assert (
        row["reason_code"] == "REVOKE_BUDGET"
        and row["before"]["state"] == "AVAILABLE"
        and row["after"]["state"] == "REVOKED"
    )
    assert row["before"]["sha256"] == row["after"]["sha256"]
    assert row["heads_after"]["policy_epoch"] == row["heads_before"]["policy_epoch"] + 1
    assert not any(
        k in json.dumps(row)
        for k in ("ciphertext", "wrapped_dek", "nonce", "signature", "document", CANARY)
    )


def test_denial_telemetry_contains_only_codes_and_correlation(f, caplog):
    import logging
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    caplog.set_level(logging.DEBUG)
    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as client:
        body = {
            **f.body,
            "base_url": "https://different.example/v1",
            "profile": "STANDARD_V1",
            "credential": {"mode": "replace", "bearer": CANARY},
            "reason": CANARY,
        }
        response = client.post(
            "/v1/admin/ai/provider-versions",
            json=body,
            headers={"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())},
        )
        assert response.status_code == 422
        assert response.json()["detail"]["correlation_id"] in caplog.text
        assert "DESTINATION_DENIED" in caplog.text and CANARY not in caplog.text
        f.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (f.admin,))
        response = client.get(
            "/v1/admin/ai/readiness", headers={"Authorization": "Bearer synthetic"}
        )
        assert response.status_code == 403 and "AUTHORIZATION_DENIED" in caplog.text
        assert response.json()["detail"]["correlation_id"] in caplog.text
    assert (
        f.db.execute(
            "select count(*) as n from app_private.audit_events where actor_user_id=%s", (f.admin,)
        ).fetchone()["n"]
        == 0
    )


def test_rollback_has_strict_receipt_and_immutable_source(f):
    pid, cid = historical_provider(f)
    source = draft_config(f, pid)
    key = uuid4()
    preview = f.service.impact(f.admin, "ROLLBACK", source)
    from app.agents.provider_configuration.contracts import ImpactMutation

    body = ImpactMutation(
        confirmation_token=preview["confirmation_token"],
        acknowledged_maximum=preview["counts"]["total"],
        reason="Synthetic",
    )
    result = f.service.mutate(
        f.admin, "ROLLBACK_CONFIG", key, body, identity=source, if_match=preview["etag"]
    )
    # A current revocation blocks new rollback, while old successful receipt remains historical.
    f.db.execute(
        "update app_private.ai_provider_credentials set state='REVOKED' where id=%s", (cid,)
    )
    assert (
        f.service.mutate(
            f.admin, "ROLLBACK_CONFIG", key, body, identity=source, if_match=preview["etag"]
        )
        == result
    )
    with pytest.raises(ControlError):
        rollback(f, source)
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.operation_configs set version=version+100 where id=%s", (source,)
        )
    assert (
        f.db.execute(
            "select status from app_private.operation_configs where id=%s", (source,)
        ).fetchone()["status"]
        == "DRAFT"
    )


def test_rollback_database_impact_receives_source_not_new_draft(f):
    pid, cid = historical_provider(f)
    source = draft_config(f, pid)
    original = f.db.execute(
        "select pg_get_functiondef("
        "'app_private.ai_configuration_impact(uuid,text)'::regprocedure) as ddl"
    ).fetchone()["ddl"]
    delegate = original.replace("ai_configuration_impact(", "a2_review_actual_impact(", 1)
    f.db.execute(delegate)
    f.db.execute(
        "alter function app_private.a2_review_actual_impact(uuid,text) owner to tn_ai_config_owner"
    )
    f.db.execute(
        "revoke all on function app_private.a2_review_actual_impact(uuid,text) from public"
    )
    # Preserve and delegate the real impact query; assert only which identity the
    # actual PL/pgSQL command supplies. The old bug passed the fresh draft UUID.
    f.db.execute(f"""create or replace function app_private.ai_configuration_impact(
        target uuid,impact_action text)
        returns jsonb language plpgsql security definer set search_path='' as $$begin
        if impact_action='ROLLBACK' and target<>'{source}'::uuid then
            raise exception 'Rollback impact must bind source' using errcode='23514'; end if;
        return app_private.a2_review_actual_impact(target,impact_action);end$$""")
    try:
        result = rollback(f, source)
        assert result["source_config_id"] == str(source) and result["id"] != str(source)
    finally:
        f.db.execute(original)
        f.db.execute("drop function app_private.a2_review_actual_impact(uuid,text)")


def test_expiration_and_old_window_do_not_reset_authorization(f):
    from psycopg.types.json import Jsonb

    pid = UUID(create(f)["id"])
    budget, permit = allow_probe(f, pid, max_calls=1)
    payload = queue_payload(f, pid, budget, permit)
    job_id = uuid4()
    # Adversarial restored synthetic ledger history. Accounting must conservatively
    # include it even outside the window, not infer unused grant capacity from dates.
    f.db.execute(
        """insert into app_private.ai_admin_jobs(id,kind,actor_id,environment,provider_id,
        credential_id,security_id,guard_security_id,budget_id,guard_budget_id,evidence_class,pins,
        request_hash,permit_id,reserved_units,unit_definition_id,created_at,deadline_at)
        values(%s,'PROVIDER_TEST',%s,%s,%s,%s,%s,%s,%s,%s,'LIVE_COMPATIBILITY',%s,%s,%s,1,
            'synthetic-test-unit',now()-interval '2 hours',now()-interval '1 hour')""",
        (
            job_id,
            f.admin,
            f.environment,
            pid,
            UUID(payload["pins"]["credential_id"]),
            UUID(payload["pins"]["security"]["id"]),
            UUID(payload["pins"]["security_guard"]["id"]),
            UUID(budget["id"]),
            UUID(budget["id"]),
            Jsonb(payload["pins"]),
            "0" * 64,
            permit,
        ),
    )
    for expired in (False, True):
        if expired:
            with f.operator.database.transaction(None) as c:
                assert (
                    c.execute("select app_private.ai_expire_admin_jobs(100) as n").fetchone()["n"]
                    >= 1
                )
            row = f.db.execute(
                "select details from app_private.audit_events where action='ai_admin_expiry' "
                "order by created_at desc limit 1"
            ).fetchone()["details"]
            # The module shares its DB: the batch may also expire earlier fixtures.
            # Verify our own job rather than assuming it is the batch's only member.
            assert row["reason_code"] == "DEADLINE_EXPIRED"
            assert any(job["id"] == str(job_id) for job in row["before"])
            assert any(
                job["id"] == str(job_id) and job["status"] == "EXPIRED" for job in row["after"]
            )
        with pytest.raises(ControlError, match="admin_test_quota_exceeded"):
            f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid)
    with f.operator.database.transaction(None) as c:
        c.execute("select app_private.ai_expire_admin_jobs(100)")
    assert (
        f.db.execute(
            "select count(*) as n from app_private.audit_events where action='ai_admin_expiry' "
            "and details->'after' @> %s",
            (Jsonb([{"id": str(job_id), "status": "EXPIRED"}]),),
        ).fetchone()["n"]
        == 1
    )

"""Actual migrations + actual A2 SQL under restricted capabilities (PGlite, not concurrency)."""

import json
from uuid import UUID, uuid4

import psycopg
import pytest
from pg_support import Bridge, Database
from provider_configuration_fixture import CANARY, LIMITS, allow_probe, fixture

from app.agents.provider_configuration.contracts import (
    ImpactMutation,
    ModelCatalogRequest,
    ProviderDraft,
)
from app.agents.provider_configuration.contracts import (
    TestRequest as ProbeRequest,
)
from app.agents.provider_configuration.crypto import ControlError
from app.agents.provider_configuration.responses import Read


@pytest.fixture(scope="module")
def bridge():
    b = Bridge()
    yield b
    b.close()


@pytest.fixture
def f(bridge, tmp_path):
    return fixture(bridge, tmp_path, lambda db, role: Database(db, role))


def create(f, key=None):
    return f.service.mutate(f.admin, "CREATE_PROVIDER", key or uuid4(), f.draft)


def catalog_policy(f):
    security = {
        **f.security,
        "id": str(uuid4()),
        "version": 2,
        "allowed_base_urls": ["https://catalog.example/v1"],
        "allowed_profiles": ["STANDARD_V1"],
    }
    f.command("REGISTER_SECURITY", f.signed(security))
    f.command("HEAD_SECURITY", {"id": security["id"]})


def test_model_catalog_http_is_admin_only_ephemeral_and_not_provider_evidence(f):
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    catalog_policy(f)
    calls = []

    def lookup(policy, request):
        assert str(policy.id) != str(f.security["id"])
        assert request["bearer"].get_secret_value() == CANARY
        calls.append(request["base_url"])
        return ["cx/gpt-5.6-luna(max)"]

    f.service.catalog_reader = lookup
    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(
            f.admin if token == "admin" else uuid4(), uuid4(), None, None, None
        )
    )
    with TestClient(app) as c:
        for actor, expected in [(None, 401), ("learner", 403), ("admin", 200)]:
            result = c.post(
                "/v1/admin/ai/models/discover",
                json={"base_url": "https://catalog.example/v1/", "bearer": CANARY},
                headers={"Authorization": f"Bearer {actor}"} if actor else {},
            )
            assert result.status_code == expected, result.text
            assert CANARY not in result.text and result.headers["cache-control"] == "no-store"
        assert result.json() == {"models": ["cx/gpt-5.6-luna(max)"]}
    assert calls == ["https://catalog.example/v1"]
    for table in ("ai_provider_versions", "ai_provider_credentials", "ai_admin_jobs"):
        assert f.db.execute(f"select count(*) as n from app_private.{table}").fetchone()["n"] == 0


@pytest.mark.parametrize("case", ["destination", "untrusted", "revoked_in_flight"])
def test_model_catalog_current_policy_guards(f, case):
    catalog_policy(f)
    request = ModelCatalogRequest.model_validate(
        {"base_url": "https://catalog.example/v1", "bearer": CANARY}
    )
    calls = []

    def revoke_trust():
        path = f.trust.directory / "trust.json"
        document = json.loads(path.read_text())
        for key in document.values():
            key["state"] = "REVOKED"
        path.write_text(json.dumps(document))

    def lookup(policy, candidate):
        calls.append(True)
        if case == "revoked_in_flight":
            revoke_trust()
        return ["SYNTHETIC-model"]

    f.service.catalog_reader = lookup
    if case == "destination":
        request = request.model_copy(update={"base_url": "https://elsewhere.example/v1"})
    if case == "untrusted":
        revoke_trust()
    with pytest.raises(ControlError):
        f.service.models(f.admin, request)
    assert len(calls) == (1 if case == "revoked_in_flight" else 0)


def test_current_security_supplies_exact_verified_limits_for_provider_form(f):
    result = f.service.read(f.admin, "policies")
    policy = Read.model_validate(result).policies["security_id"]
    assert policy.status == "AVAILABLE" and policy.signature == "VALID"
    assert policy.limits.model_dump() == LIMITS
    assert policy.ref.model_dump() == f.body["security_policy_ref"]
    assert CANARY not in json.dumps(result)
    assert (
        f.db.execute("select count(*) as n from app_private.ai_provider_versions").fetchone()["n"]
        == 0
    )
    draft = ProviderDraft.model_validate_json(
        json.dumps(
            {
                **f.body,
                "security_policy_ref": policy.ref.model_dump(),
                "limits": policy.limits.model_dump(),
            }
        )
    )
    created = f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), draft)
    row = f.db.execute(
        "select config from app_private.ai_provider_versions where id=%s", (created["id"],)
    ).fetchone()["config"]
    assert row["security_policy_ref"] == f.body["security_policy_ref"]
    assert row["limits"] == LIMITS


def test_untrusted_current_security_never_returns_form_limits(f):
    path = f.trust.directory / "trust.json"
    document = json.loads(path.read_text())
    for key in document.values():
        key["state"] = "REVOKED"
    path.write_text(json.dumps(document))
    result = f.service.read(f.admin, "policies")
    policy = Read.model_validate(result).policies["security_id"]
    assert policy.status == "BLOCKED"
    assert policy.limits is None and policy.ref is None and policy.signature is None
    assert "limits" not in result["policies"]["security_id"]


def test_encrypted_create_mask_and_no_secret_receipt(f):
    result = create(f)
    assert result["state"] == "DRAFT" and result["credential_display"] == "********"
    row = f.db.execute(
        "select * from app_private.ai_provider_credentials where id=%s", (result["credential_id"],)
    ).fetchone()
    assert CANARY not in json.dumps(row, default=str)
    envelope = {
        k: row[k]
        for k in (
            "ciphertext",
            "nonce",
            "wrapped_dek",
            "wrap_nonce",
            "kek_version",
            "binding",
            "algorithm",
        )
    }
    assert f.keys.decrypt(envelope, row["binding"])["bearer"] == CANARY
    projection = f.service.read(f.admin, "provider", UUID(result["id"]))
    receipt = f.db.execute(
        "select * from app_private.request_receipts where user_id=%s", (f.admin,)
    ).fetchall()
    assert CANARY not in json.dumps([projection, receipt], default=str)
    assert not any(k in json.dumps(projection) for k in ("ciphertext", "wrapped_dek"))


def test_same_key_replay_after_retirement_and_secret_change_conflict(f):
    key = uuid4()
    result = create(f, key)
    pid = UUID(result["id"])
    impact = f.service.impact(f.admin, "RETIRE", pid)
    request = ImpactMutation(
        confirmation_token=impact["confirmation_token"],
        acknowledged_maximum=0,
        reason="Synthetic test",
    )
    mutation_key = uuid4()
    retired = f.service.mutate(
        f.admin, "RETIRE_PROVIDER", mutation_key, request, identity=pid, if_match=impact["etag"]
    )
    assert (
        f.service.mutate(
            f.admin, "RETIRE_PROVIDER", mutation_key, request, identity=pid, if_match=impact["etag"]
        )
        == retired
    )
    assert create(f, key) == result
    changed = {
        **f.body,
        "credential": {
            "mode": "replace",
            "bearer": "SYNTHETIC_DIFFERENT",
            "vendor": "SYNTHETIC_VENDOR_247",
        },
    }
    with pytest.raises(ControlError, match="idempotency_conflict"):
        f.service.mutate(
            f.admin, "CREATE_PROVIDER", key, ProviderDraft.model_validate_json(json.dumps(changed))
        )


def test_no_active_config_independent_probe_admission_and_cancel(f):
    result = create(f)
    pid = UUID(result["id"])
    budget, permit = allow_probe(f, pid)
    body = ProbeRequest(
        budget_policy_id=UUID(budget["id"]),
        permit_id=permit,
        reservation_units=1,
        deadline_seconds=10,
        reason="Synthetic test",
    )
    key = uuid4()
    job = f.service.mutate(f.admin, "QUEUE_TEST", key, body, identity=pid)
    assert job["execution_available"] is False and job["status"] == "QUEUED"
    assert f.service.mutate(f.admin, "QUEUE_TEST", key, body, identity=pid) == job
    row = f.db.execute(
        "select * from app_private.ai_admin_jobs where id=%s", (job["id"],)
    ).fetchone()
    assert row["operation_config_id"] is None and row["provider_calls"] == 0
    assert row["pins"]["provider_hash"] == result["config_fingerprint"]
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.ai_provider_versions set state='VERIFIED' where id=%s", (pid,)
        )
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.ai_admin_jobs set status='SUCCEEDED',finished_at=now() where id=%s",
            (job["id"],),
        )


def test_no_permit_no_job_or_calls(f):
    result = create(f)
    with pytest.raises(ControlError):
        f.service.mutate(
            f.admin,
            "QUEUE_TEST",
            uuid4(),
            ProbeRequest(
                budget_policy_id=uuid4(),
                permit_id=uuid4(),
                reservation_units=1,
                deadline_seconds=10,
                reason="Synthetic",
            ),
            identity=UUID(result["id"]),
        )
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where actor_id=%s", (f.admin,)
        ).fetchone()["n"]
        == 0
    )


def test_reuse_wrong_destination_rejected(f):
    result = create(f)
    changed = {
        **f.body,
        "base_url": "https://different.example/v1",
        "profile": "STANDARD_V1",
        "credential": {"mode": "reuse", "id": result["credential_id"]},
    }
    with pytest.raises(ControlError):
        f.service.mutate(
            f.admin,
            "CREATE_PROVIDER",
            uuid4(),
            ProviderDraft.model_validate_json(json.dumps(changed)),
        )


def test_unauthorized_and_locked_admin(f):
    learner = uuid4()
    f.db.execute("insert into auth.users(id,raw_user_meta_data) values(%s,'{}')", (learner,))
    for user in (learner,):
        with pytest.raises(ControlError, match="forbidden"):
            f.service.read(user, "providers")
    f.db.execute("update public.profiles set account_status='LOCKED' where id=%s", (f.admin,))
    with pytest.raises(ControlError, match="forbidden"):
        f.service.read(f.admin, "providers")


@pytest.mark.parametrize(
    "role",
    ["anon", "authenticated", "service_role", "tn_agents", "tn_learning", "tn_ai_policy_operator"],
)
def test_private_store_not_readable(f, role):
    f.db.execute("begin")
    try:
        f.db.execute(f"set local role {role}")
        with pytest.raises(psycopg.Error):
            f.db.execute("select ciphertext from app_private.ai_provider_credentials")
    finally:
        f.db.execute("rollback")


def test_admin_metadata_only_and_operator_no_payload(f):
    assert not f.db.execute(
        "select has_table_privilege('tn_operations',"
        "'app_private.ai_provider_credentials','SELECT') as yes"
    ).fetchone()["yes"]
    assert not f.db.execute(
        "select has_column_privilege('tn_ai_registry_owner',"
        "'app_private.ai_provider_credentials','ciphertext','SELECT') as yes"
    ).fetchone()["yes"]
    assert not f.db.execute(
        "select has_function_privilege('tn_operations',"
        "'app_private.ai_operator_command(text,text,bigint,uuid,text,jsonb)','EXECUTE') as yes"
    ).fetchone()["yes"]


def test_signature_tamper_and_policy_revocation(f):
    signed = f.signed({**f.security, "id": str(uuid4()), "version": 2})
    signed["signature"] = signed["signature"][:-4] + "AAAA"
    with pytest.raises(ControlError):
        f.command("REGISTER_SECURITY", signed)
    f.command("REVOKE_SECURITY", {"id": f.security["id"]})
    with pytest.raises(ControlError):
        create(f)


def test_stale_impact_atomic_no_mutation(f):
    result = create(f)
    pid = UUID(result["id"])
    preview = f.service.impact(f.admin, "RETIRE", pid)
    create(f)
    body = ImpactMutation(
        confirmation_token=preview["confirmation_token"], acknowledged_maximum=0, reason="Synthetic"
    )
    with pytest.raises(ControlError, match="impact_changed"):
        f.service.mutate(
            f.admin, "RETIRE_PROVIDER", uuid4(), body, identity=pid, if_match=preview["etag"]
        )
    assert f.service.read(f.admin, "provider", pid)["provider"]["state"] == "DRAFT"


def test_cursor_epoch_and_read_only(f):
    create(f)
    create(f)
    page = f.service.read(f.admin, "providers", limit=1)
    assert page["next_cursor"]
    next_page = f.service.read(f.admin, "providers", limit=1, cursor=page["next_cursor"])
    assert next_page["items"][0]["id"] != page["items"][0]["id"]
    create(f)
    with pytest.raises(ControlError, match="pagination_snapshot_expired"):
        f.service.read(f.admin, "providers", limit=1, cursor=page["next_cursor"])


@pytest.mark.parametrize("model", ["SYNTHETIC-model", "cx/gpt-5.6-luna(max)", "invalid model"])
def test_real_admin_http_creation_and_mask(f, model):
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as c:
        response = c.post(
            "/v1/admin/ai/provider-versions",
            json={**f.body, "model": model},
            headers={"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())},
        )
        if model == "invalid model":
            assert response.status_code == 422
            assert response.json()["detail"]["code"] == "invalid_provider_model"
            assert model not in response.text and CANARY not in response.text
            assert response.headers["cache-control"] == "no-store"
            return
        assert response.status_code == 201, response.json()
        assert CANARY not in response.text and response.json()["credential_display"] == "********"
        stored = f.service.read(f.admin, "provider", UUID(response.json()["id"]))
        assert stored["provider"]["model"] == model


def test_v2_config_draft_history_and_direct_activation_blocked(f):
    from psycopg.types.json import Jsonb

    from app.agents.provider_configuration.contracts import ConfigDraft

    source = f.db.execute(
        """insert into app_private.operation_configs(version,settings,created_by)
        select coalesce(max(version),0)+1,%s,%s from app_private.operation_configs returning id""",
        (Jsonb({"non_ai_section": {"preserve": True}, "ai_agent": {"version": "ai-v1"}}), f.admin),
    ).fetchone()["id"]
    result = create(f)
    draft = f.service.mutate(
        f.admin,
        "CREATE_CONFIG",
        uuid4(),
        ConfigDraft(
            source_id=UUID(str(source)),
            generation_provider_id=UUID(result["id"]),
            reason="Synthetic",
        ),
    )
    row = f.db.execute(
        "select * from app_private.operation_configs where id=%s", (draft["id"],)
    ).fetchone()
    assert row["settings"]["non_ai_section"] == {"preserve": True}
    assert str(row["ai_generation_provider_id"]) == result["id"]
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.operation_configs set status='ACTIVE' where id=%s", (draft["id"],)
        )
    with pytest.raises(psycopg.Error):
        f.db.execute(
            "update app_private.operation_configs set settings='{}' where id=%s", (draft["id"],)
        )
    safe = f.service.read(f.admin, "config", UUID(draft["id"]))
    assert "non_ai_section" not in json.dumps(safe)


def test_sql_audit_failure_rolls_back_credential_provider_and_receipt(f):
    f.db.execute("""create function public.a2_fail_audit() returns trigger
        language plpgsql as $$begin
        if new.action='ai_configuration_create_provider' then
            raise exception 'SYNTHETIC AUDIT FAILURE'; end if;
        return new;end$$""")
    f.db.execute("""create trigger a2_fail_audit before insert on app_private.audit_events
        for each row execute function public.a2_fail_audit()""")
    try:
        with pytest.raises(ControlError) as failure:
            create(f)
        assert failure.value.status == 503
        assert failure.value.code == "configuration_database_unavailable"
        for table, column in [
            ("ai_provider_credentials", "created_by"),
            ("ai_provider_versions", "created_by"),
            ("request_receipts", "user_id"),
        ]:
            assert (
                f.db.execute(
                    f"select count(*) as n from app_private.{table} where {column}=%s", (f.admin,)
                ).fetchone()["n"]
                == 0
            )
    finally:
        f.db.execute("drop trigger a2_fail_audit on app_private.audit_events")
        f.db.execute("drop function public.a2_fail_audit()")


def test_policy_cas_and_historical_operator_replay(f):
    p = {**f.security, "id": str(uuid4()), "version": 2}
    signed = f.signed(p)
    epoch = f.epoch()
    op = uuid4()
    first = f.operator.run("REGISTER_SECURITY", epoch, op, signed)
    assert f.operator.run("REGISTER_SECURITY", epoch, op, signed) == first
    with pytest.raises(ControlError, match="operator_idempotency_conflict"):
        f.operator.run("REGISTER_SECURITY", epoch, op, {**signed, "signature": "AAAA"})
    with pytest.raises(psycopg.Error):
        f.operator.run("HEAD_SECURITY", 0, uuid4(), {"id": p["id"]})


def test_bounded_quota_and_window_survives_policy_replacement(f):
    result = create(f)
    pid = UUID(result["id"])
    budget, permit = allow_probe(f, pid, units=1, concurrent=1)

    def request(b, p):
        return ProbeRequest(
            budget_policy_id=UUID(b["id"]),
            permit_id=p,
            reservation_units=1,
            deadline_seconds=10,
            reason="Synthetic",
        )

    f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), request(budget, permit), identity=pid)
    replacement, new_permit = allow_probe(f, pid, units=1, concurrent=1, version=2)
    with pytest.raises(ControlError, match="admin_test_quota_exceeded"):
        f.service.mutate(
            f.admin, "QUEUE_TEST", uuid4(), request(replacement, new_permit), identity=pid
        )


def test_kek_rewrap_command_replay_preserves_provider_fingerprint(f):
    import os

    from app.agents.provider_configuration.crypto import encode

    result = create(f)
    cid = result["credential_id"]
    before = f.db.execute(
        "select * from app_private.ai_provider_credentials where id=%s", (cid,)
    ).fetchone()
    keyfile = f.path / "kek.json"
    ring = json.loads(keyfile.read_bytes())
    ring["current"] = "two"
    ring["keys"]["two"] = encode(os.urandom(32))
    keyfile.write_text(json.dumps(ring))
    epoch = f.epoch()
    op = uuid4()
    first = f.operator.run("REWRAP", epoch, op, {"id": cid})
    assert f.operator.run("REWRAP", epoch, op, {"id": cid}) == first
    after = f.db.execute(
        "select * from app_private.ai_provider_credentials where id=%s", (cid,)
    ).fetchone()
    assert (
        after["ciphertext"] == before["ciphertext"]
        and after["binding"] == before["binding"]
        and after["kek_version"] == "two"
    )
    assert (
        f.service.read(f.admin, "provider", UUID(result["id"]))["provider"]["config_fingerprint"]
        == result["config_fingerprint"]
    )


@pytest.mark.parametrize(
    "path",
    [
        "/providers",
        "/policies/current",
        "/operation-configs/current",
        "/operation-configs",
        "/readiness",
    ],
)
def test_safe_read_http_contracts(f, path):
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(f.admin, uuid4(), None, None, None)
    )
    create(f)
    with TestClient(app) as c:
        response = c.get("/v1/admin/ai" + path, headers={"Authorization": "Bearer synthetic"})
        assert response.status_code == 200, response.json()
        assert CANARY not in response.text and "snapshot_ref" in response.json()


def test_invalid_key_missing_vendor_and_unknown_fields_are_safe_422(f):
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as c:
        for body in [
            {**f.body, "credential": {"mode": "replace", "bearer": CANARY}},
            {**f.body, "credential": {"mode": "replace", "bearer": "********", "vendor": CANARY}},
            {**f.body, "limits": {**f.body["limits"], "max_concurrency": True}},
            {**f.body, "base_url": "http://127.0.0.1"},
        ]:
            r = c.post(
                "/v1/admin/ai/provider-versions",
                json=body,
                headers={"Authorization": "Bearer synthetic", "Idempotency-Key": str(uuid4())},
            )
            assert r.status_code == 422 and CANARY not in r.text


def test_standalone_embedding_revision_and_registry_dimension_guard(f):
    from psycopg.types.json import Jsonb

    # Separate provider purpose/key/credential; no generation-provider bootstrap dependency.
    model = "synthetic-embed"
    space = "synthetic-" + uuid4().hex
    f.db.execute(
        "insert into app_private.embedding_models(id,provider,model_name,dimensions,config) "
        "values(%s,'TEST',%s,3,%s)",
        (space, model, Jsonb({"evidence": "SYNTHETIC_TEST_ONLY"})),
    )
    policy = {
        **f.security,
        "id": str(uuid4()),
        "version": 2,
        "allowed_base_urls": ["https://embeddings.example/v1"],
        "allowed_profiles": ["STANDARD_V1"],
    }
    signed = f.signed(policy)
    f.command("REGISTER_SECURITY", signed)
    f.command("HEAD_SECURITY", {"id": policy["id"]})
    body = {
        **f.body,
        "provider_key": str(uuid4()),
        "purpose": "EMBEDDING",
        "base_url": "https://embeddings.example/v1",
        "adapter": "OPENAI_EMBEDDINGS_V1",
        "profile": "STANDARD_V1",
        "model": model,
        "embedding_space_id": space,
        "dimensions": 3,
        "dimensions_mode": "NATIVE",
        "credential": {"mode": "replace", "bearer": CANARY},
        "security_policy_ref": {
            "id": policy["id"],
            "version": 2,
            "sha256": signed["sha256"],
            "environment": f.environment,
        },
    }
    result = f.service.mutate(
        f.admin, "CREATE_PROVIDER", uuid4(), ProviderDraft.model_validate_json(json.dumps(body))
    )
    assert (
        f.service.read(f.admin, "provider", UUID(result["id"]))["provider"]["purpose"]
        == "EMBEDDING"
    )
    with pytest.raises(ControlError):
        f.service.mutate(
            f.admin,
            "CREATE_PROVIDER",
            uuid4(),
            ProviderDraft.model_validate_json(json.dumps({**body, "dimensions": 4})),
        )


def test_target_readiness_reports_pinned_security_and_retired_state(f):
    result = create(f)
    pid = UUID(result["id"])
    ready = f.service.read(f.admin, "provider_readiness", pid)
    assert ready["pinned_refs"]["provider"]["sha256"] == result["config_fingerprint"]
    assert ready["can_activate_ai"] is False
    preview = f.service.impact(f.admin, "RETIRE", pid)
    f.service.mutate(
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
    )
    retired = f.service.read(f.admin, "provider_readiness", pid)
    assert "PROVIDER_RETIRED_OR_REVOKED" in retired["blockers"]
    assert any(
        g["name"] == "provider_lifecycle" and g["status"] == "BLOCKED" for g in retired["gates"]
    )


def test_sql_admin_command_cannot_skip_impact_cas(f):
    from pg_support import Database
    from psycopg.types.json import Jsonb

    from app.core.database import DatabaseUnavailable

    result = create(f)
    with pytest.raises(DatabaseUnavailable):
        with Database(f.db, "tn_operations").transaction(f.admin) as c:
            c.execute(
                "select app_private.ai_configuration_command('RETIRE_PROVIDER',%s)",
                (Jsonb({"id": result["id"], "environment": f.environment}),),
            )
    assert f.service.read(f.admin, "provider", UUID(result["id"]))["provider"]["state"] == "DRAFT"


def test_a6_verification_requires_explicit_scoped_contract_without_promotion(f):
    """Real API/service/SQL, not a seeded VERIFIED row or a fabricated live result."""
    from types import SimpleNamespace

    from fastapi.testclient import TestClient

    from app.core.settings import Settings
    from app.identity.principal import Principal
    from app.main import create_app

    result = create(f)
    pid = UUID(result["id"])
    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda token: Principal(f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as client:
        response = client.post(
            f"/v1/admin/ai/provider-versions/{pid}/verify",
            headers={"Authorization": "Bearer synthetic"},
        )
    assert response.status_code == 422
    assert response.json()["detail"]["code"] == "invalid_configuration_request"
    assert response.headers["cache-control"] == "no-store"
    assert CANARY not in response.text
    assert f.service.read(f.admin, "provider", pid)["provider"]["state"] == "DRAFT"
    assert (
        f.db.execute(
            "select state from app_private.ai_provider_credentials where id=%s",
            (result["credential_id"],),
        ).fetchone()["state"]
        == "STAGED"
    )
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_admin_jobs where environment=%s",
            (f.environment,),
        ).fetchone()["n"]
        == 0
    )


def test_cloudflare_embedding_draft_persists_exact_namespace_under_restricted_role(f):
    space = "synthetic-cf-bge-m3-" + uuid4().hex
    f.db.execute(
        "insert into app_private.embedding_models(id,provider,model_name,dimensions) "
        "values(%s,'TEST','@cf/baai/bge-m3',1024)",
        (space,),
    )
    base_url = "https://api.cloudflare.com/client/v4/accounts/" + "0" * 32 + "/ai/v1"
    security = {
        **f.security,
        "id": str(uuid4()),
        "version": 2,
        "allowed_base_urls": [base_url],
        "allowed_profiles": ["STANDARD_V1"],
    }
    signed = f.signed(security)
    f.command("REGISTER_SECURITY", signed)
    f.command("HEAD_SECURITY", {"id": security["id"]})
    draft = ProviderDraft.model_validate_json(
        json.dumps(
            {
                **f.body,
                "purpose": "EMBEDDING",
                "base_url": base_url,
                "adapter": "OPENAI_EMBEDDINGS_V1",
                "profile": "STANDARD_V1",
                "model": "@cf/baai/bge-m3",
                "credential": {"mode": "replace", "bearer": CANARY},
                "embedding_space_id": space,
                "dimensions": 1024,
                "dimensions_mode": "NATIVE",
                "security_policy_ref": {
                    "id": security["id"],
                    "version": 2,
                    "sha256": signed["sha256"],
                    "environment": f.environment,
                },
            }
        )
    )
    created = f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), draft)
    row = f.db.execute(
        "select config->>'model' as model,purpose,(config->>'dimensions')::integer as "
        "dimensions,state from app_private.ai_provider_versions where id=%s",
        (created["id"],),
    ).fetchone()
    assert row == {
        "model": "@cf/baai/bge-m3",
        "purpose": "EMBEDDING",
        "dimensions": 1024,
        "state": "DRAFT",
    }

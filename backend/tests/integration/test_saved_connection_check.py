"""Connectivity observes /models without inference authority or lifecycle promotion."""

import json
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from pg_support import Bridge, Database
from provider_configuration_fixture import CANARY, fixture

from app.agents.provider_configuration.contracts import ProviderDraft
from app.agents.provider_configuration.crypto import ControlError
from app.core.settings import Settings
from app.identity.principal import Principal
from app.main import create_app


@pytest.fixture(scope="module")
def bridge():
    b = Bridge()
    # Match hosted hardening: even private custom owners cannot use managed Auth.
    b.execute("revoke usage on schema auth from tn_provider_runtime_owner")
    yield b
    b.close()


@pytest.fixture
def f(bridge, tmp_path):
    f = fixture(bridge, tmp_path, lambda db, role: Database(db, role))
    policy = {
        **f.security,
        "id": str(uuid4()),
        "version": 2,
        "allowed_base_urls": ["https://catalog.example/v1"],
        "allowed_profiles": ["STANDARD_V1"],
    }
    f.command("REGISTER_SECURITY", f.signed(policy))
    f.command("HEAD_SECURITY", {"id": policy["id"]})
    with f.service.transaction(f.admin) as c:
        row, _ = f.service.policy(c, policy["id"], "SECURITY")
    draft = f.draft.model_dump(mode="json")
    draft.update(
        base_url="https://catalog.example/v1",
        adapter="OPENAI_CHAT_COMPLETIONS_V1",
        profile="STANDARD_V1",
        chat_token_parameter="max_completion_tokens",
        credential={"mode": "replace", "bearer": CANARY},
        security_policy_ref={
            k: str(row[k]) if k == "id" else row[k]
            for k in ("id", "version", "sha256", "environment")
        },
    )
    created = f.service.mutate(
        f.admin, "CREATE_PROVIDER", uuid4(), ProviderDraft.model_validate_json(json.dumps(draft))
    )
    f.identity = UUID(str(created["id"]))
    f.model = draft["model"]
    return f


def test_saved_check_uses_stored_key_and_creates_no_jobs_proofs_or_activation(f):
    calls = []

    def lookup(policy, request):
        assert request["base_url"] == "https://catalog.example/v1"
        assert request["bearer"].get_secret_value() == CANARY
        assert policy.allowed_base_urls == ("https://catalog.example/v1",)
        calls.append(True)
        return [f.model]

    f.service.catalog_reader = lookup

    def counts():
        return [
            f.db.scalar(f"select count(*) id from app_private.{t}")
            for t in (
                "ai_admin_jobs",
                "ai_runtime_calls",
                "ai_provider_verifications",
                "operation_configs",
                "ai_connection_setups",
            )
        ]

    before = counts()
    app = create_app(Settings(_env_file=None))
    app.state.provider_configuration_service = f.service
    app.state.token_verifier = SimpleNamespace(
        verify=lambda _: Principal(f.admin, uuid4(), None, None, None)
    )
    with TestClient(app) as client:
        r = client.post(
            f"/v1/admin/ai/provider-versions/{f.identity}/check-connection",
            json={},
            headers={"Authorization": "Bearer synthetic"},
        )
    assert r.status_code == 200 and r.headers["cache-control"] == "no-store"
    assert r.json()["status"] == "CONNECTED" and r.json()["model"] == f.model
    assert set(r.json()) == {"provider_id", "status", "model", "model_count", "checked_at"}
    assert CANARY not in r.text and "ciphertext" not in r.text and len(calls) == 1
    assert counts() == before
    assert (
        f.db.scalar(
            "select state id from app_private.ai_provider_versions where id=%s", (f.identity,)
        )
        == "DRAFT"
    )
    assert f.service.heads(f.db)["test_budget_id"] is None


@pytest.mark.parametrize(
    "case", ["learner", "retired", "revoked_key", "missing_model", "revoked_in_flight"]
)
def test_saved_check_rejects_unauthorized_or_stale_connections(f, case):
    calls = []

    def lookup(policy, request):
        calls.append(True)
        if case == "revoked_in_flight":
            f.db.execute(
                "delete from app_private.user_roles where user_id=%s and role_code='admin'",
                (f.admin,),
            )
        return [] if case == "missing_model" else [f.model]

    f.service.catalog_reader = lookup
    if case == "retired":
        f.db.execute(
            "update app_private.ai_provider_versions set state='RETIRED' where id=%s", (f.identity,)
        )
    if case == "revoked_key":
        f.db.execute(
            "update app_private.ai_provider_credentials set state='REVOKED' "
            "where id=(select credential_id from app_private.ai_provider_versions where id=%s)",
            (f.identity,),
        )
    with pytest.raises(ControlError):
        f.service.check_connection(uuid4() if case == "learner" else f.admin, f.identity)
    assert len(calls) == (1 if case in ("missing_model", "revoked_in_flight") else 0)


def test_client_and_worker_roles_cannot_read_saved_check_context(f):
    assert not f.db.scalar(
        "select has_schema_privilege('tn_provider_runtime_owner','auth','USAGE') id"
    )
    for role in (
        "anon",
        "authenticated",
        "service_role",
        "tn_learning",
        "tn_agents",
        "tn_provider_admin_worker",
    ):
        assert not f.db.scalar(
            "select has_function_privilege(%s,"
            "'app_private.ai_connection_check_context(uuid,text)','EXECUTE') id",
            (role,),
        )

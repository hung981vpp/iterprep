"""Additional synthetic-only F01-F04 fixtures shared with native tests."""

import copy
from uuid import UUID, uuid4

from psycopg.types.json import Jsonb
from pydantic import SecretStr

from app.agents.provider_configuration.contracts import ConfigDraft, ImpactMutation
from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest
from app.agents.provider_configuration.crypto import canonical, sha


def create(f):
    return f.service.mutate(f.admin, "CREATE_PROVIDER", uuid4(), f.draft)


def request(budget, permit, *, units=1, seconds=10, reason="Synthetic review"):
    return ProbeRequest(
        budget_policy_id=UUID(budget["id"]),
        permit_id=permit,
        reservation_units=units,
        deadline_seconds=seconds,
        reason=reason,
    )


def queue_payload(f, pid, budget, permit, *, units=1, seconds=30, deadline=None):
    with f.service.transaction(f.admin, write=True) as c:
        provider = f.service.provider(c, pid)
        heads = f.service.heads(c)
        from app.agents.provider_configuration.service import ref, stamp

        pins = {}
        for key, identity, kind in [
            ("security", provider["security_id"], "SECURITY"),
            ("security_guard", heads["security_id"], "SECURITY"),
            ("budget", UUID(budget["id"]), "BUDGET"),
            ("budget_guard", heads["test_budget_id"], "BUDGET"),
        ]:
            row, _ = f.service.policy(c, identity, kind, require_current=False)
            pins[key] = ref(row)
        _, proposed = f.service.proposed_deadline(c, seconds)
        pins.update(
            provider_id=str(pid),
            provider_hash=provider["config_sha256"],
            credential_id=str(provider["credential_id"]),
        )
        return dict(
            id=str(uuid4()),
            environment=f.environment,
            provider_id=str(pid),
            budget_id=budget["id"],
            permit_id=str(permit),
            reserved_units=units,
            deadline_seconds=seconds,
            deadline_at=stamp(deadline or proposed),
            pins=pins,
            request_hash="0" * 64,
        )


def sql_queue(f, payload):
    with f.service.transaction(f.admin, write=True) as c:
        return c.execute(
            "select app_private.ai_configuration_command('QUEUE_TEST',%s) as r", (Jsonb(payload),)
        ).fetchone()["r"]


def replace_budget(f, budget, **changes):
    updated = {
        **copy.deepcopy(budget),
        "id": str(uuid4()),
        "version": budget["version"] + 1,
        **changes,
    }
    f.command("REGISTER_BUDGET", f.signed(updated))
    f.command("HEAD_BUDGET", {"id": updated["id"]})
    return updated


def historical_provider(f):
    """Trusted test bootstrap ONLY, never an application approval or live evidence.

    Root access exists only in disposable fixtures. Runtime SQL still cannot promote
    DRAFT to VERIFIED/USABLE. Model a previously verified historical reference so the
    rollback-positive path can be exercised without adding A3/A6 implementation.
    """
    assert f.environment.startswith("test_")
    original = create(f)
    row = f.db.execute(
        "select * from app_private.ai_provider_versions where id=%s", (original["id"],)
    ).fetchone()
    pid, cid, key = uuid4(), uuid4(), uuid4()
    config = {
        **row["config"],
        "id": str(pid),
        "provider_key": str(key),
        "credential_id": str(cid),
        "version": 1,
    }
    binding = dict(
        credential_id=str(cid),
        provider_key=str(key),
        purpose=config["purpose"],
        base_url=config["base_url"],
        environment=f.environment,
        format=1,
    )
    envelope = f.keys.encrypt(
        binding, SecretStr("SYNTHETIC_HISTORY_ONLY"), SecretStr("SYNTHETIC_VENDOR")
    )
    f.db.execute(
        """insert into app_private.ai_provider_credentials(
        id,provider_key,purpose,base_url,environment,
        binding,ciphertext,nonce,wrapped_dek,wrap_nonce,kek_version,algorithm,state,created_by)
        values(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,'USABLE',%s)""",
        (
            cid,
            key,
            config["purpose"],
            config["base_url"],
            f.environment,
            Jsonb(binding),
            envelope["ciphertext"],
            envelope["nonce"],
            envelope["wrapped_dek"],
            envelope["wrap_nonce"],
            envelope["kek_version"],
            envelope["algorithm"],
            f.admin,
        ),
    )
    f.db.execute(
        """insert into app_private.ai_provider_versions(id,provider_key,version,environment,purpose,
        credential_id,security_id,config,canonical_config,config_sha256,state,created_by)
        values(%s,%s,1,%s,%s,%s,%s,%s,%s,%s,'VERIFIED',%s)""",
        (
            pid,
            key,
            f.environment,
            config["purpose"],
            cid,
            row["security_id"],
            Jsonb(config),
            canonical(config).decode(),
            sha(config),
            f.admin,
        ),
    )
    return pid, cid


def draft_config(f, provider_id=None):
    source = f.db.execute(
        """insert into app_private.operation_configs(version,settings,created_by)
        select coalesce(max(version),0)+1,%s,%s from app_private.operation_configs returning id""",
        (Jsonb({"keep_non_ai": {"synthetic": True}, "ai_agent": {"version": "ai-v1"}}), f.admin),
    ).fetchone()["id"]
    result = f.service.mutate(
        f.admin,
        "CREATE_CONFIG",
        uuid4(),
        ConfigDraft(
            source_id=UUID(str(source)),
            generation_provider_id=provider_id,
            reason="Synthetic review",
        ),
    )
    return UUID(result["id"])


def rollback(f, source, *, preview=None, key=None):
    preview = preview or f.service.impact(f.admin, "ROLLBACK", source)
    body = ImpactMutation(
        confirmation_token=preview["confirmation_token"],
        acknowledged_maximum=preview["counts"]["total"],
        reason="Synthetic rollback",
    )
    return f.service.mutate(
        f.admin, "ROLLBACK_CONFIG", key or uuid4(), body, identity=source, if_match=preview["etag"]
    )

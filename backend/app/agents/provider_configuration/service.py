"""Admin-only A2 control plane; model-name lookup never admits inference or activation."""

import hmac
import time
from contextlib import contextmanager
from datetime import datetime
from uuid import UUID, uuid4

from psycopg.types.json import Jsonb

from app.core.database import DatabaseUnavailable

from .contracts import NewCredential
from .crypto import ControlError, Keyrings, canonical, sha
from .model_catalog import ModelCatalogReader
from .policies import PolicyTrust, permits_provider, validate_test_policy


def stamp(value):
    return value.isoformat() if isinstance(value, datetime) else value


def value(row):
    if row is None:
        raise ControlError("resource_not_found", 404)
    return row


def ref(row):
    return {
        "id": str(row["id"]),
        "version": row["version"],
        "sha256": row["sha256"],
        "environment": row["environment"],
    }


class ConfigurationService:
    def __init__(
        self, database, environment, keys: Keyrings, trust: PolicyTrust, *, setup_enabled=False
    ):
        self.database, self.environment, self.keys, self.trust = database, environment, keys, trust
        self.setup_enabled = setup_enabled
        self.catalog_reader = ModelCatalogReader()

    def models(self, user, request):
        # Reuse current signed destination/limits and actual admin authority.
        with self.transaction(user) as c:
            heads = self.heads(c)
            if not heads or not heads["security_id"]:
                raise ControlError("operator_policy_unavailable", 503)
            row, policy = self.policy(c, heads["security_id"], "SECURITY")
            pinned = ref(row)
            if request.base_url not in policy.allowed_base_urls:
                raise ControlError("provider_destination_not_allowed", 422)
            if (
                "STANDARD_V1" not in policy.allowed_profiles
                or request.base_url == "https://api.xingchiapi.com/v1"
            ):
                raise ControlError("provider_unsupported_capability", 422)
        # No transaction held during network I/O; credentials remain in memory only.
        models = self.catalog_reader(
            policy,
            {
                "base_url": request.base_url,
                "bearer": request.bearer,
                "policy_sha256": pinned["sha256"],
            },
        )
        # Discard a result if admin access or the current policy changed in flight.
        with self.transaction(user) as c:
            heads = self.heads(c)
            if not heads or str(heads["security_id"]) != str(policy.id):
                raise ControlError("configuration_conflict")
            self.policy(c, policy.id, "SECURITY")
        return {"models": models}

    def connection_setup(self, user, session, command, *, identity, key=None):
        with self.transaction(user, write=command == "START") as c:
            if command == "START" and not self.setup_enabled:
                raise ControlError("setup_worker_unavailable", 503)
            payload = {
                "environment": self.environment,
                "session_id": str(session),
                "provider_id" if command == "START" else "id": str(identity),
            }
            if key is not None:
                payload["key"] = str(key)
            result = c.execute(
                "select app_private.ai_connection_setup(%s,%s) as r", (command, Jsonb(payload))
            ).fetchone()["r"]
            return value(result)

    def check_connection(self, user, identity):
        """Read /models only: no inference, job, permit, proof or activation."""
        from pydantic import SecretStr

        from app.agents.provider_transport.contracts import Limits

        with self.transaction(user) as c:
            provider = self.provider(c, identity)
            cfg = provider["config"]
            if cfg["profile"] != "STANDARD_V1":
                raise ControlError("provider_unsupported_capability", 422)
            heads = self.heads(c)
            if not heads or not heads["security_id"]:
                raise ControlError("operator_policy_unavailable", 503)
            pinned_row, pinned = self.policy(c, provider["security_id"], "SECURITY")
            _, current = self.policy(c, heads["security_id"], "SECURITY")
            if ref(pinned_row) != cfg["security_policy_ref"]:
                raise ControlError("policy_reference_mismatch")
            if any(
                cfg["base_url"] not in p.allowed_base_urls
                or "STANDARD_V1" not in p.allowed_profiles
                for p in (pinned, current)
            ):
                raise ControlError("provider_destination_not_allowed", 422)
            encrypted = c.execute(
                "select app_private.ai_connection_check_context(%s,%s) as v",
                (identity, self.environment),
            ).fetchone()["v"]
            secret = self.keys.decrypt(
                encrypted,
                {
                    "credential_id": str(provider["credential_id"]),
                    "provider_key": str(provider["provider_key"]),
                    "purpose": provider["purpose"],
                    "base_url": cfg["base_url"],
                    "environment": self.environment,
                    "format": 1,
                },
            )
            policy = pinned.model_copy(
                update={
                    "allowed_base_urls": (cfg["base_url"],),
                    "limits": Limits.model_validate_json(
                        __import__("json").dumps(
                            {
                                k: min(
                                    v, current.limits.model_dump()[k], pinned.limits.model_dump()[k]
                                )
                                for k, v in cfg["limits"].items()
                            }
                        )
                    ),
                    "denied_networks": tuple(
                        sorted(set(pinned.denied_networks) | set(current.denied_networks))
                    ),
                }
            )
            guard = heads["security_id"]
        try:
            models = self.catalog_reader(
                policy,
                {
                    "base_url": cfg["base_url"],
                    "bearer": SecretStr(secret["bearer"] or ""),
                    "policy_sha256": pinned_row["sha256"],
                },
            )
        finally:
            secret.clear()
            encrypted.clear()
        # Ignore an in-flight result if authorization or the saved connection changed.
        with self.transaction(user) as c:
            latest = self.provider(c, identity)
            credential = self.credential(c, latest["credential_id"])
            if (
                latest["state"] not in ("DRAFT", "VERIFIED")
                or credential["state"] == "REVOKED"
                or self.heads(c)["security_id"] != guard
            ):
                raise ControlError("configuration_conflict")
            self.policy(c, guard, "SECURITY")
            self.policy(c, provider["security_id"], "SECURITY")
            checked = c.execute("select clock_timestamp() as t").fetchone()["t"]
        if cfg["model"] not in models:
            raise ControlError("provider_model_unavailable", 422)
        return {
            "provider_id": str(identity),
            "status": "CONNECTED",
            "model": cfg["model"],
            "model_count": len(models),
            "checked_at": stamp(checked),
        }

    @contextmanager
    def transaction(self, user, *, write=False):
        if self.database is None:
            raise ControlError("configuration_database_unavailable", 503)
        try:
            with self.database.transaction(user, read_only=not write) as c:
                if write:
                    c.execute("select pg_advisory_xact_lock(247,9)")
                if not c.execute("select app_private.has_app_role('admin') as allowed").fetchone()[
                    "allowed"
                ]:
                    raise ControlError("forbidden", 403)
                yield c
        except DatabaseUnavailable as exc:
            state = getattr(exc.__cause__, "sqlstate", "")
            if state == "23505":
                raise ControlError("configuration_conflict") from None
            if state == "23514":
                raise ControlError("configuration_not_eligible") from None
            if state == "42501":
                raise ControlError("forbidden", 403) from None
            if state == "PT429":
                raise ControlError("admin_test_quota_exceeded", 429) from None
            raise ControlError("configuration_database_unavailable", 503) from None

    def epochs(self, c):
        row = c.execute("""select catalog_epoch,operation_epoch
            from app_private.ai_operator_policy_heads
            where environment='_catalog'""").fetchone()
        head = self.heads(c)
        return {**row, "policy_epoch": head["policy_epoch"] if head else 0}

    def observation(self, c):
        return {
            "read_at": stamp(c.execute("select transaction_timestamp() as t").fetchone()["t"]),
            "snapshot_ref": self.epochs(c),
        }

    def heads(self, c):
        return c.execute(
            "select * from app_private.ai_operator_policy_heads where environment=%s",
            (self.environment,),
        ).fetchone()

    def policy(self, c, identity, kind, *, require_current=True):
        table = {"SECURITY": "ai_security_policies", "BUDGET": "ai_budget_policies"}[kind]
        row = c.execute(
            f"select * from app_private.{table} where id=%s and environment=%s",
            (identity, self.environment),
        ).fetchone()
        return value(row), self.trust.check_row(row, require_current=require_current)

    def provider(self, c, identity):
        return value(
            c.execute(
                "select * from app_private.ai_provider_versions where id=%s and environment=%s",
                (identity, self.environment),
            ).fetchone()
        )

    def credential(self, c, identity):
        row = c.execute(
            "select app_private.ai_credential_metadata(%s) as m", (identity,)
        ).fetchone()["m"]
        if row is None or row["environment"] != self.environment:
            raise ControlError("resource_not_found", 404)
        return row

    def validate_signatures(self, result, *, historical=False):
        if result.get("available") is False or not result.get("policies"):
            raise ControlError("configuration_not_eligible")
        for row in result["policies"]:
            self.trust.check_row(row, require_current=not historical)
        for row in result.get("lineage_policies", []):
            self.trust.check_row(row, require_current=False)

    def activation(self, c, identity):
        from app.rag.indexes.config import ManagedConfig

        result = c.execute(
            "select app_private.ai_activation_read(%s) as r", (identity,)
        ).fetchone()["r"]
        self.validate_signatures(result)
        row = c.execute(
            "select settings from app_private.operation_configs where id=%s", (identity,)
        ).fetchone()
        ManagedConfig.model_validate_json(__import__("json").dumps(row["settings"]["ai_agent"]))
        return result

    def verification(self, c, provider):
        row = c.execute(
            "select id from app_private.ai_provider_verifications where provider_id=%s "
            "order by created_at desc,id desc limit 1",
            (provider,),
        ).fetchone()
        if not row:
            raise ControlError("provider_verification_missing")
        result = c.execute(
            "select app_private.ai_verification_read(%s) as r", (row["id"],)
        ).fetchone()["r"]
        self.validate_signatures(result)
        return result

    def provider_projection(self, c, row):
        cred = self.credential(c, row["credential_id"])
        proof = None
        try:
            if row["state"] == "VERIFIED":
                proof = self.verification(c, row["id"])
        except ControlError:
            pass
        enabled = False
        if proof and row["config"].get("data_scope", "OPERATIONAL") == "OPERATIONAL":
            active = c.execute(
                "select id from app_private.operation_configs where status='ACTIVE' "
                "and ai_environment=%s "
                "and %s in (ai_generation_provider_id,ai_embedding_provider_id)",
                (self.environment, row["id"]),
            ).fetchone()
            if active:
                try:
                    self.activation(c, active["id"])
                    enabled = True
                except ControlError:
                    pass
        return {
            "enabled_for_app": enabled,
            "id": str(row["id"]),
            "provider_key": str(row["provider_key"]),
            "version": row["version"],
            "state": row["state"],
            "purpose": row["purpose"],
            "created_at": stamp(row["created_at"]),
            "config_fingerprint": row["config_sha256"],
            "base_url": row["config"]["base_url"],
            "model": row["config"]["model"],
            "adapter": row["config"]["adapter"],
            "profile": row["config"]["profile"],
            "credential_id": str(row["credential_id"]),
            "credential_configured": True,
            "credential_display": "********",
            "credential_state": cred["state"],
            "data_scope": row["config"].get("data_scope", "OPERATIONAL"),
            "verification_ref": proof["ref"] if proof else None,
            "capabilities": (
                "VERIFIED_TEST"
                if row["config"].get("data_scope") == "TEST"
                else "LIVE_COMPATIBILITY"
            )
            if proof
            else "UNKNOWN",
            "activation_blockers": []
            if proof
            else ["A6_LIVE_ACCEPTANCE_REQUIRED", "LIVE_CHECK_REQUIRED"],
        }

    def config_projection(self, c, row):
        ai = row["settings"].get("ai_agent", {})
        # Never reflect unrestricted settings, even historical values supplied outside this API.
        providers = {}
        for name, column in (
            ("generation", "ai_generation_provider_id"),
            ("embedding", "ai_embedding_provider_id"),
        ):
            if row.get(column):
                provider = self.provider(c, row[column])
                providers[name] = {
                    "id": str(provider["id"]),
                    "version": provider["version"],
                    "sha256": provider["config_sha256"],
                    "state": provider["state"],
                }
        budget = None
        if row.get("ai_execution_budget_id"):
            b = c.execute(
                "select * from app_private.ai_budget_policies where id=%s",
                (row["ai_execution_budget_id"],),
            ).fetchone()
            budget = {"ref": ref(b), "state": b["state"]} if b else None
        ready = False
        if ai.get("runtime_status") == "VERIFIED_V1":
            try:
                self.activation(c, row["id"])
                ready = True
            except ControlError:
                pass
        return {
            "id": str(row["id"]),
            "version": row["version"],
            "status": row["status"],
            "created_at": stamp(row["created_at"]),
            "fingerprint": sha(row["settings"]),
            "ai_contract": ai.get("version") if ai.get("version") in ("ai-v1", "ai-v2") else None,
            "data_scope": ai.get("policy", ai).get("purpose")
            if ai.get("policy", ai).get("purpose") in ("TEST", "OPERATIONAL")
            else None,
            "source_config_id": str(row["ai_source_config_id"])
            if row.get("ai_source_config_id")
            else None,
            "provider_refs": providers,
            "execution_budget": budget,
            "usable_for_v2": ready,
            "blockers": []
            if ready
            else ["A6_LIVE_ACCEPTANCE_REQUIRED", "LIVE_VERIFICATION_REQUIRED"],
        }

    def read(self, user, resource, identity=None, *, limit=25, cursor=None, filters=None):
        with self.transaction(user) as c:
            result = self.observation(c)
            if resource == "current":
                row = c.execute(
                    "select * from app_private.operation_configs where status='ACTIVE'"
                ).fetchone()
                result.update(
                    current=self.config_projection(c, row) if row else None,
                    state="ACTIVE" if row else "NO_ACTIVE_CONFIG",
                    etag=f"operation-head:{result['snapshot_ref']['operation_epoch']}",
                )
            elif resource == "provider":
                result["provider"] = self.provider_projection(c, self.provider(c, identity))
            elif resource == "config":
                row = value(
                    c.execute(
                        "select * from app_private.operation_configs where id=%s "
                        "and (ai_environment is null or ai_environment=%s)",
                        (identity, self.environment),
                    ).fetchone()
                )
                result["configuration"] = self.config_projection(c, row)
            elif resource == "job":
                row = value(
                    c.execute(
                        """select id,status,actor_id,deadline_at,evidence_class,result_code,
                    reserved_units,unit_definition_id from app_private.ai_admin_jobs
                    where id=%s and actor_id=%s and environment=%s""",
                        (identity, user, self.environment),
                    ).fetchone()
                )
                result["job"] = {
                    k: str(v) if isinstance(v, (UUID, datetime)) else v
                    for k, v in row.items()
                    if k != "actor_id"
                }
                result["execution_available"] = False
                result["blocker"] = "A6_LIVE_AUTHORIZATION_REQUIRED"
            elif resource in ("providers", "configs"):
                result.update(self.page(c, resource, limit, cursor, filters or {}))
            elif resource == "policies":
                heads = self.heads(c)
                policies = {}
                for key, kind in (
                    ("security_id", "SECURITY"),
                    ("test_budget_id", "BUDGET"),
                    ("execution_budget_id", "BUDGET"),
                    ("ingestion_budget_id", "BUDGET"),
                ):
                    policies[key] = None
                    if heads and heads[key]:
                        try:
                            row, document = self.policy(c, heads[key], kind)
                            policies[key] = {
                                "ref": ref(row),
                                "status": "AVAILABLE",
                                "signature": "VALID",
                            }
                            if key == "security_id":
                                policies[key]["limits"] = document.limits.model_dump(mode="json")
                        except ControlError:
                            policies[key] = {"status": "BLOCKED", "reason": "POLICY_UNAVAILABLE"}
                result.update(
                    environment=self.environment,
                    policies=policies,
                    policy_epoch=heads["policy_epoch"] if heads else 0,
                )
            else:
                blockers = [
                    "A6_LIVE_ACCEPTANCE_REQUIRED",
                    "LIVE_VERIFICATION_REQUIRED",
                ]
                gates = [
                    {
                        "name": "runtime_v2",
                        "status": "BLOCKED",
                        "reason": "A6_LIVE_ACCEPTANCE_REQUIRED",
                    },
                    {
                        "name": "derived_index",
                        "status": "BLOCKED",
                        "reason": "A6_LIVE_ACCEPTANCE_REQUIRED",
                    },
                    {
                        "name": "live_compatibility",
                        "status": "NOT_RUN",
                        "reason": "A6_AUTHORIZATION_REQUIRED",
                    },
                ]
                pinned_refs = {}
                heads = self.heads(c)
                bootstrap = False
                security_ready = False
                if identity is not None:
                    if resource == "provider_readiness":
                        provider = self.provider(c, identity)
                        credential = self.credential(c, provider["credential_id"])
                        pinned_refs["provider"] = {
                            "id": str(provider["id"]),
                            "version": provider["version"],
                            "sha256": provider["config_sha256"],
                            "environment": self.environment,
                        }
                        for name, valid, reason in (
                            (
                                "provider_lifecycle",
                                provider["state"] in ("DRAFT", "VERIFIED"),
                                "PROVIDER_RETIRED_OR_REVOKED",
                            ),
                            (
                                "credential_lifecycle",
                                credential["state"] != "REVOKED",
                                "CREDENTIAL_REVOKED",
                            ),
                        ):
                            gates.append(
                                {
                                    "name": name,
                                    "status": "PASS" if valid else "BLOCKED",
                                    "reason": "ELIGIBLE_FOR_ADMISSION" if valid else reason,
                                }
                            )
                            if not valid:
                                blockers.append(reason)
                        try:
                            row, policy = self.policy(c, provider["security_id"], "SECURITY")
                            pinned_refs["security"] = ref(row)
                            if ref(row) != provider["config"]["security_policy_ref"]:
                                raise ControlError("policy_reference_mismatch")
                            gates.append(
                                {
                                    "name": "pinned_security",
                                    "status": "PASS",
                                    "reason": "SIGNATURE_VALID",
                                }
                            )
                        except ControlError:
                            blockers.append("PINNED_SECURITY_UNAVAILABLE")
                            gates.append(
                                {
                                    "name": "pinned_security",
                                    "status": "BLOCKED",
                                    "reason": "POLICY_UNAVAILABLE",
                                }
                            )
                    elif resource == "config_readiness":
                        value(
                            c.execute(
                                "select id from app_private.operation_configs where id=%s",
                                (identity,),
                            ).fetchone()
                        )
                try:
                    if not heads or not heads["security_id"]:
                        raise ControlError("policy_bootstrap_required", 503)
                    self.policy(c, heads["security_id"], "SECURITY")
                    security_ready = True
                    if heads["test_budget_id"]:
                        self.policy(c, heads["test_budget_id"], "BUDGET")
                        bootstrap = True
                except ControlError:
                    blockers.append("POLICY_BOOTSTRAP_REQUIRED")
                result.update(
                    control_plane_ready=True,
                    can_create_provider_draft=security_ready,
                    can_queue_live_test=False,
                    test_admission_configured=bootstrap,
                    can_activate_ai=False,
                    ready_for_activation=False,
                    ready_for_new_work=False,
                    blockers=blockers,
                    gates=gates,
                    pinned_refs=pinned_refs,
                    indexes={
                        "status": "IMPLEMENTED",
                        "reason": "EXACT_INDEX_AND_LIVE_ACCEPTANCE_REQUIRED",
                    },
                )
            if resource == "readiness":
                current = c.execute(
                    (
                        "select id from app_private.operation_configs where "
                        "status='ACTIVE' and ai_environment=%s"
                    ),
                    (self.environment,),
                ).fetchone()
                identity = current["id"] if current else None
            if resource in ("config_readiness", "readiness") and identity is not None:
                try:
                    self.activation(c, identity)
                    status = c.execute(
                        "select status from app_private.operation_configs where id=%s", (identity,)
                    ).fetchone()["status"]
                    result.update(
                        can_activate_ai=status == "DRAFT",
                        ready_for_activation=status == "DRAFT",
                        ready_for_new_work=status == "ACTIVE",
                        blockers=[],
                        gates=[
                            {
                                "name": "guarded_activation",
                                "status": "PASS",
                                "reason": "EXACT_VERIFICATIONS_AND_INDEX_ELIGIBLE",
                            }
                        ],
                    )
                except ControlError:
                    pass
            elif resource == "provider_readiness":
                try:
                    proof = self.verification(c, identity)
                    result.update(
                        blockers=[],
                        gates=[
                            {
                                "name": "provider_verification",
                                "status": "PASS",
                                "reason": "VERIFIED_TEST"
                                if proof["body"]["data_scope"] == "TEST"
                                else "LIVE_COMPATIBILITY",
                            }
                        ],
                    )
                except ControlError:
                    pass
            return result

    def page(self, c, resource, limit, cursor, filters):
        table = {"providers": "ai_provider_versions", "configs": "operation_configs"}[resource]
        epoch = self.epochs(c)["catalog_epoch"]
        high = after = None
        if cursor:
            pin = self.keys.untoken("cursor-v1", cursor)
            if (
                pin.get("environment") != self.environment
                or pin["resource"] != resource
                or pin["filters"] != filters
                or pin["epoch"] != epoch
                or pin["expires"] < time.time()
            ):
                raise ControlError("pagination_snapshot_expired")
            high, after = pin["high"], pin["after"]
        where, params = [], []
        if resource == "providers":
            where.append("environment=%s")
            params.append(self.environment)
        else:
            where.append("(ai_environment is null or ai_environment=%s)")
            params.append(self.environment)
        for k, v in filters.items():
            column = {"purpose": "purpose", "state": "state", "status": "status"}[k]
            where.append(f"{column}=%s")
            params.append(v)
        if high:
            where.append("(created_at,id)<= (%s::timestamptz,%s::uuid)")
            params.extend(high)
        if after:
            where.append("(created_at,id)< (%s::timestamptz,%s::uuid)")
            params.extend(after)
        rows = c.execute(
            f"select * from app_private.{table} "
            + ("where " + " and ".join(where) if where else "")
            + " order by created_at desc,id desc limit %s",
            tuple(params + [limit + 1]),
        ).fetchall()
        visible = rows[:limit]
        next_cursor = None
        if len(rows) > limit:

            def position(r):
                return [stamp(r["created_at"]), str(r["id"])]

            next_cursor = self.keys.token(
                "cursor-v1",
                {
                    "resource": resource,
                    "environment": self.environment,
                    "filters": filters,
                    "epoch": epoch,
                    "high": high or position(rows[0]),
                    "after": position(visible[-1]),
                    "expires": int(time.time()) + 600,
                },
            )
        return {
            "items": [
                self.provider_projection(c, r)
                if resource == "providers"
                else self.config_projection(c, r)
                for r in visible
            ],
            "next_cursor": next_cursor,
        }

    def target(self, c, kind, identity):
        if kind == "RETIRE":
            return self.provider(c, identity)["config_sha256"]
        if kind == "REVOKE":
            cred = self.credential(c, identity)
            return sha({k: cred[k] for k in ("id", "provider_key", "purpose", "base_url", "state")})
        row = value(
            c.execute(
                "select * from app_private.operation_configs where id=%s "
                "and (ai_environment is null or ai_environment=%s)",
                (identity, self.environment),
            ).fetchone()
        )
        return sha({"settings": row["settings"], "status": row["status"]})

    def impact(self, user, kind, identity):
        with self.transaction(user) as c:
            result = self.observation(c)
            counts = c.execute(
                "select app_private.ai_configuration_impact(%s,%s) as counts", (identity, kind)
            ).fetchone()["counts"]
            pin = {
                "action": kind,
                "id": str(identity),
                "target": self.target(c, kind, identity),
                "epochs": result["snapshot_ref"],
                "expires": int(time.time()) + 300,
                "counts": counts,
                "environment": self.environment,
            }
            result.update(
                action=kind,
                target_id=str(identity),
                counts=counts,
                confirmation_token=self.keys.token("impact-v1", pin),
                expires_at=pin["expires"],
                etag=f"operation-head:{result['snapshot_ref']['operation_epoch']}",
            )
            return result

    def proposed_deadline(self, c, seconds):
        row = c.execute(
            """select clock_timestamp() as admitted_at,
            clock_timestamp()+make_interval(secs=>%s) as deadline_at""",
            (seconds,),
        ).fetchone()

        def aware(v):
            return (
                v if isinstance(v, datetime) else datetime.fromisoformat(v.replace("Z", "+00:00"))
            )

        return aware(row["admitted_at"]), aware(row["deadline_at"])

    def validate_rollback(self, c, identity):
        refs = c.execute(
            "select app_private.ai_validate_rollback_source(%s,%s) as refs",
            (identity, self.environment),
        ).fetchone()["refs"]
        # SQL checks mutable availability/validity against server time. Independently
        # verify signatures against operator trust; no caller-provided verified flags.
        for item in refs["policies"]:
            row, _ = self.policy(c, UUID(item["id"]), item["kind"], require_current=False)
            if ref(row) != {k: item[k] for k in ("id", "version", "sha256", "environment")}:
                raise ControlError("policy_reference_mismatch")
        source = c.execute(
            "select settings from app_private.operation_configs where id=%s", (identity,)
        ).fetchone()
        if source["settings"].get("ai_agent", {}).get("runtime_status") == "VERIFIED_V1":
            self.activation(c, identity)
        return refs

    def mutate(self, user, operation, key, body, *, identity=None, if_match=None):
        data = body.model_dump(mode="json") if body is not None else {}
        if operation == "CREATE_PROVIDER" and "data_scope" not in body.model_fields_set:
            data.pop("data_scope", None)  # Preserve legacy receipt/config canonical bytes.
        if operation == "QUEUE_TEST" and data.get("probe_kind") is None:
            data.pop("probe_kind", None)  # Preserve existing request/receipt identity exactly.
        if operation == "CREATE_PROVIDER" and isinstance(body.credential, NewCredential):
            data["credential"] = {
                "mode": "replace",
                "bearer": body.credential.bearer.get_secret_value()
                if body.credential.bearer
                else None,
                "vendor": body.credential.vendor.get_secret_value()
                if body.credential.vendor
                else None,
            }
        request = {
            "operation": operation,
            "target": str(identity) if identity else None,
            "body": data,
            "if_match": if_match,
        }
        with self.transaction(user, write=True) as c:
            prior = c.execute(
                """select * from app_private.request_receipts
                where user_id=%s and operation=%s and idempotency_key=%s""",
                (user, "ai_config:" + operation, key),
            ).fetchone()
            version, digest = self.keys.mac(
                "receipt-v1", request, prior["integrity_key_version"] if prior else None
            )
            if prior:
                if not hmac.compare_digest(digest, prior["request_hash"]):
                    raise ControlError("idempotency_conflict")
                return prior["response_meta"]
            payload = {"environment": self.environment, "id": str(uuid4())}
            command = operation
            if operation == "CREATE_PROVIDER":
                row, security = self.policy(c, body.security_policy_ref.id, "SECURITY")
                if ref(row) != body.security_policy_ref.model_dump(mode="json"):
                    raise ControlError("policy_reference_mismatch")
                permits_provider(security, body)
                heads = self.heads(c)
                if not heads or not heads["security_id"]:
                    raise ControlError("policy_bootstrap_required", 503)
                _, guard = self.policy(c, heads["security_id"], "SECURITY")
                permits_provider(guard, body)
                cid = (
                    body.credential.id
                    if not isinstance(body.credential, NewCredential)
                    else uuid4()
                )
                config = body.model_dump(mode="json", exclude={"credential", "reason"})
                if "data_scope" not in body.model_fields_set:
                    config.pop("data_scope", None)
                next_version = c.execute(
                    "select coalesce(max(version),0)+1 as v from app_private.ai_provider_versions "
                    "where provider_key=%s",
                    (body.provider_key,),
                ).fetchone()["v"]
                config.update(
                    id=payload["id"],
                    version=next_version,
                    environment=self.environment,
                    credential_id=str(cid),
                )
                if isinstance(body.credential, NewCredential):
                    binding = {
                        "credential_id": str(cid),
                        "provider_key": str(body.provider_key),
                        "purpose": body.purpose,
                        "base_url": body.base_url,
                        "environment": self.environment,
                        "format": 1,
                    }
                    payload["envelope"] = self.keys.encrypt(
                        binding, body.credential.bearer, body.credential.vendor
                    )
                else:
                    cred = self.credential(c, cid)
                    if (
                        any(
                            cred[k] != str(config[k])
                            for k in ("provider_key", "purpose", "base_url", "environment")
                        )
                        or cred["state"] == "REVOKED"
                    ):
                        raise ControlError("credential_binding_mismatch")
                payload.update(
                    config=config, canonical_config=canonical(config).decode(), sha256=sha(config)
                )
            elif operation in (
                "RETIRE_PROVIDER",
                "REVOKE_CREDENTIAL",
                "ROLLBACK_CONFIG",
                "ACTIVATE_CONFIG",
            ):
                kind = {
                    "RETIRE_PROVIDER": "RETIRE",
                    "REVOKE_CREDENTIAL": "REVOKE",
                    "ROLLBACK_CONFIG": "ROLLBACK",
                    "ACTIVATE_CONFIG": "ACTIVATE",
                }[operation]
                pin = self.keys.untoken("impact-v1", body.confirmation_token)
                epochs = self.epochs(c)
                if (
                    pin.get("action") != kind
                    or pin.get("id") != str(identity)
                    or pin.get("environment") != self.environment
                ):
                    raise ControlError("impact_changed")
                counts = c.execute(
                    "select app_private.ai_configuration_impact(%s,%s) as counts", (identity, kind)
                ).fetchone()["counts"]
                if (
                    pin["epochs"] != epochs
                    or pin["expires"] < time.time()
                    or pin["target"] != self.target(c, kind, identity)
                    or counts["total"] > body.acknowledged_maximum
                    or body.acknowledged_maximum > pin["counts"]["total"]
                    or if_match != f"operation-head:{epochs['operation_epoch']}"
                ):
                    raise ControlError("impact_changed")
                if operation == "ACTIVATE_CONFIG":
                    self.activation(c, identity)
                payload.update(
                    id=str(identity),
                    source_id=str(identity),
                    expected_epochs=epochs,
                    acknowledged_maximum=body.acknowledged_maximum,
                )
                if operation == "ROLLBACK_CONFIG":
                    self.validate_rollback(c, identity)
                    payload["id"] = str(uuid4())
            elif operation == "CREATE_CONFIG":
                providers = {}
                for name, pid in [
                    ("generation", body.generation_provider_id),
                    ("embedding", body.embedding_provider_id),
                ]:
                    if pid:
                        provider = self.provider(c, pid)
                        if provider["purpose"] != (
                            "GENERATION" if name == "generation" else "EMBEDDING"
                        ):
                            raise ControlError("provider_purpose_mismatch")
                        providers[name] = str(pid)
                if body.execution_budget_id:
                    _, budget = self.policy(c, body.execution_budget_id, "BUDGET")
                    if budget.budget_class != "AI_EXECUTION":
                        raise ControlError("budget_class_mismatch")
                payload.update(
                    source_id=str(body.source_id),
                    bindings={
                        "version": "ai-v2",
                        "environment": self.environment,
                        "providers": providers,
                        "execution_budget_id": str(body.execution_budget_id)
                        if body.execution_budget_id
                        else None,
                        "runtime_status": "A3_A4_UNAVAILABLE",
                    },
                )
            elif operation == "QUEUE_TEST":
                provider = self.provider(c, identity)
                self.credential(c, provider["credential_id"])
                heads = self.heads(c)
                if not heads or not heads["security_id"] or not heads["test_budget_id"]:
                    raise ControlError("policy_bootstrap_required", 503)
                admitted_at, deadline_at = self.proposed_deadline(c, body.deadline_seconds)
                pins = {}
                for name, pid, kind in [
                    ("security", provider["security_id"], "SECURITY"),
                    ("security_guard", heads["security_id"], "SECURITY"),
                    ("budget", body.budget_policy_id, "BUDGET"),
                    ("budget_guard", heads["test_budget_id"], "BUDGET"),
                ]:
                    row, doc = self.policy(c, pid, kind, require_current=False)
                    validate_test_policy(
                        doc,
                        provider,
                        user,
                        body.permit_id,
                        body.reservation_units,
                        admitted_at,
                        deadline_at,
                    )
                    pins[name] = ref(row)
                    if kind == "SECURITY":
                        from types import SimpleNamespace

                        from app.agents.provider_transport.contracts import Limits

                        permits_provider(
                            doc,
                            SimpleNamespace(
                                base_url=provider["config"]["base_url"],
                                profile=provider["config"]["profile"],
                                limits=Limits.model_validate(provider["config"]["limits"]),
                            ),
                        )
                pins.update(
                    provider_id=str(identity),
                    provider_hash=provider["config_sha256"],
                    credential_id=str(provider["credential_id"]),
                )
                from app.agents.provider_runtime.probes import schema_hash

                payload["probe_schema_sha256"] = schema_hash(
                    body.probe_kind or "AUTO_V1",
                    provider["purpose"],
                    registry_id=provider["embedding_space_id"],
                    dimensions=provider["config"].get("dimensions"),
                )
                payload.update(
                    provider_id=str(identity),
                    budget_id=str(body.budget_policy_id),
                    permit_id=str(body.permit_id),
                    reserved_units=body.reservation_units,
                    deadline_seconds=body.deadline_seconds,
                    deadline_at=stamp(deadline_at),
                    probe_kind=body.probe_kind,
                    pins=pins,
                    request_hash=digest,
                )
            elif operation == "CANCEL_TEST":
                payload["id"] = str(identity)
            elif operation == "VERIFY_PROVIDER":
                policy_row, _ = self.policy(c, body.security_policy_ref.id, "SECURITY")
                if ref(policy_row) != body.security_policy_ref.model_dump(mode="json"):
                    raise ControlError("policy_reference_mismatch")
                payload.update(
                    provider_id=str(identity),
                    security_id=str(body.security_policy_ref.id),
                    acceptance_id=str(body.acceptance_id),
                )
                evidence = c.execute(
                    "select app_private.ai_acceptance_read(%s) as r", (Jsonb(payload),)
                ).fetchone()["r"]
                self.validate_signatures(evidence)
            else:
                raise ControlError("feature_unavailable", 503)
            if operation in ("QUEUE_TEST", "CANCEL_TEST"):
                function = (
                    "ai_queue_provider_test"
                    if operation == "QUEUE_TEST"
                    else "ai_cancel_provider_test"
                )
                result = c.execute(
                    f"select app_private.{function}(%s) as result", (Jsonb(payload),)
                ).fetchone()["result"]
            elif operation in ("VERIFY_PROVIDER", "ACTIVATE_CONFIG"):
                function = (
                    "ai_verify_provider"
                    if operation == "VERIFY_PROVIDER"
                    else "ai_activate_operation"
                )
                result = c.execute(
                    f"select app_private.{function}(%s) as result", (Jsonb(payload),)
                ).fetchone()["result"]
            else:
                result = c.execute(
                    "select app_private.ai_configuration_command(%s,%s) as result",
                    (command, Jsonb(payload)),
                ).fetchone()["result"]
            c.execute(
                """insert into app_private.request_receipts(
                    user_id,operation,idempotency_key,request_hash,
                resource_id,response_meta,integrity_key_version) values(%s,%s,%s,%s,%s,%s,%s)""",
                (
                    user,
                    "ai_config:" + operation,
                    key,
                    digest,
                    UUID(result["id"]),
                    Jsonb(result),
                    version,
                ),
            )
            return result

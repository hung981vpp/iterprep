"""Resolve exact admitted identities; transport never gets database authority."""

import json
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from ipaddress import ip_address, ip_network
from urllib.parse import urlsplit
from uuid import NAMESPACE_URL, UUID, uuid5

from pydantic import SecretStr

from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import ControlError, canonical, sha
from app.agents.provider_configuration.policies import permits_provider, validate_test_policy
from app.agents.provider_transport.adapters import (
    ChatCompletionsAdapter,
    OpenAIEmbeddingsAdapter,
    ResponsesAdapter,
    XingchiResponsesAdapter,
)
from app.agents.provider_transport.contracts import (
    BudgetPolicyRef,
    CallBudget,
    Credentials,
    Limits,
    ProviderRef,
    ProviderSpec,
    SecurityPolicy,
    SecurityPolicyRef,
    VersionRef,
    private_endpoint,
)
from app.agents.provider_transport.transport import SecureTransport

from .contracts import PROBE_MAX_OUTPUT_TOKENS, PROBE_SUITE, PROBE_UNIT, ExecutionPins
from .probes import schema_hash


def instant(value):
    return (
        value
        if isinstance(value, datetime)
        else datetime.fromisoformat(value.replace("Z", "+00:00"))
    )


def typed(model, value):
    return model.model_validate_json(json.dumps(value))


def reference(row):
    return {
        k: str(row[k]) if k == "id" else row[k] for k in ("id", "version", "sha256", "environment")
    }


def runtime_private_endpoint(base_url, purpose, securities):
    endpoint = private_endpoint(base_url, purpose, securities)
    if urlsplit(base_url).hostname.endswith(".ts.net") and endpoint is None:
        raise ControlError("private_endpoint_unavailable")
    if endpoint and any(
        ip_address(address) in ip_network(network)
        for policy in securities
        for network in policy.denied_networks
        for address in endpoint.peer_addresses
    ):
        raise ControlError("private_endpoint_unavailable")
    return endpoint


@dataclass(frozen=True, repr=False)
class Resolved:
    spec: ProviderSpec
    credentials: Credentials = field(repr=False)
    policy: SecurityPolicy
    budget: CallBudget
    guard_refs: tuple[tuple[str, str], ...]
    call_id: UUID | None = None


class AdapterFactory:
    """Only production composition. Tests inject a distinct synthetic port factory."""

    evidence_class = "LIVE_COMPATIBILITY"

    def create(self, resolved):
        transport = SecureTransport(resolved.policy)
        spec = resolved.spec
        cls = (
            OpenAIEmbeddingsAdapter
            if spec.purpose == "EMBEDDING"
            else XingchiResponsesAdapter
            if spec.profile == "XINGCHI_RESPONSES_V1"
            else ChatCompletionsAdapter
            if spec.adapter == "OPENAI_CHAT_COMPLETIONS_V1"
            else ResponsesAdapter
        )
        return cls(spec, resolved.credentials, transport)


class ProviderResolver:
    def __init__(self, keys, trust, *, legacy=None, factory=None, admission=None):
        self.keys, self.trust, self.legacy = keys, trust, legacy
        self.admission = admission
        self.factory = factory if factory is not None else AdapterFactory()

    def for_job(self, claimed, *, actor=None):
        """Explicit legacy path; never rescue missing/invalid v2 pins using .env."""
        if claimed.get("provider_execution_pins") is not None:
            pins = typed(ExecutionPins, claimed["provider_execution_pins"])
            if self.admission is None:
                raise ProviderError("ai_v2_index_unavailable")
            if actor is None:
                raise ProviderError("provider_owner_required")
            from .facade import PinnedProviderFacade

            return PinnedProviderFacade(actor, claimed, pins, self.admission, self.factory)
        policy = claimed.get("model_config", {}).get("policy", {})
        if policy.get("version") != "ai-v1" or self.legacy is None:
            raise ProviderError("provider_resolution_unavailable")
        return self.legacy

    def resolve_probe(self, context):
        try:
            return self._resolve_probe(context)
        except (ValueError, KeyError, TypeError, StopIteration):
            raise ControlError("provider_pin_mismatch") from None

    def _resolve_probe(self, context):
        """Called inside short authorization TX: any signature/AEAD error rolls it back."""
        job, row, encrypted = context["job"], context["provider"], context["credential"]
        cfg = json.loads(row["canonical_config"])
        if (
            cfg != row["config"]
            or sha(cfg) != row["config_sha256"]
            or canonical(cfg).decode() != row["canonical_config"]
            or str(row["id"]) != str(job["provider_id"])
            or row["config_sha256"] != job["pins"]["provider_hash"]
            or str(row["credential_id"]) != str(encrypted["id"])
            or str(row["security_id"]) != str(job["security_id"])
        ):
            raise ControlError("provider_pin_mismatch")
        if job["probe_suite"] != PROBE_SUITE or job["probe_schema_sha256"] != schema_hash(
            job["probe_kind"],
            row["purpose"],
            registry_id=row["embedding_space_id"],
            dimensions=cfg.get("dimensions"),
        ):
            raise ControlError("provider_pin_mismatch")
        for name in ("id", "provider_key", "version", "environment", "purpose", "credential_id"):
            expected = row[name] if name == "version" else str(row[name])
            if cfg[name] != expected:
                raise ControlError("provider_pin_mismatch")
        if job["unit_definition_id"] != PROBE_UNIT:
            raise ControlError("provider_budget_unit_unsupported")
        actor = UUID(str(job["actor_id"]))
        now, deadline = instant(context["now"]), instant(job["deadline_at"])
        call = context.get("call")
        if (
            not call
            or any(
                str(call[k]) != str(job[v])
                for k, v in (
                    ("admin_job_id", "id"),
                    ("actor_id", "actor_id"),
                    ("environment", "environment"),
                    ("lease_token", "lease_token"),
                    ("provider_id", "provider_id"),
                    ("security_id", "security_id"),
                    ("budget_id", "budget_id"),
                )
            )
            or call["status"] != "AUTHORIZED"
            or call["finished_at"] is not None
            or instant(call["deadline_at"]) != min(instant(job["lease_until"]), deadline)
            or instant(call["deadline_at"]) <= now
        ):
            raise ControlError("provider_call_mismatch")
        policies = []
        for policy_row in context["security"] + context["budgets"]:
            policy = self.trust.check_row(policy_row, require_current=False)
            validate_test_policy(
                policy,
                row,
                actor,
                UUID(str(job["permit_id"])),
                job["reserved_units"],
                now,
                deadline,
            )
            if policy.kind == "BUDGET" and deadline > instant(job["created_at"]) + timedelta(
                seconds=policy.deadline_seconds
            ):
                raise ControlError("provider_budget_deadline_incompatible")
            if policy.kind == "SECURITY":
                from types import SimpleNamespace

                permits_provider(
                    policy,
                    SimpleNamespace(
                        base_url=cfg["base_url"],
                        profile=cfg["profile"],
                        limits=typed(Limits, cfg["limits"]),
                    ),
                )
            policies.append((policy_row, policy))
        # All admission-time and current guard references remain checked; no last-known-good cache.
        for name, identity in (
            ("security", job["security_id"]),
            ("security_guard", job["guard_security_id"]),
            ("budget", job["budget_id"]),
            ("budget_guard", job["guard_budget_id"]),
        ):
            policy_row = next((r for r, _ in policies if str(r["id"]) == str(identity)), None)
            if policy_row is None or reference(policy_row) != job["pins"][name]:
                raise ControlError("provider_policy_pin_mismatch")
        return self.bind(context, policies)

    def bind(self, context, policies, *, budget=None, embedding_space=None):
        """Shared exact binding construction AFTER purpose-specific admission/verification."""
        job, row, encrypted = context["job"], context["provider"], context["credential"]
        cfg = json.loads(row["canonical_config"])
        if cfg.get("data_scope") == "TEST" and self.factory.evidence_class != "SYNTHETIC_CONTRACT":
            raise ControlError("test_provider_requires_isolated_factory")
        now, deadline = instant(context["now"]), instant(job["deadline_at"])
        call = context["call"]
        securities = [p for _, p in policies if p.kind == "SECURITY"]
        if not securities or not any(p.kind == "BUDGET" for _, p in policies):
            raise ControlError("operator_policy_unavailable", 503)
        original = next(p for r, p in policies if str(r["id"]) == str(row["security_id"]))
        # Effective restrictions derive from all guards; the original signed ref is not rewritten.
        effective_limits = {
            key: min([value] + [p.limits.model_dump()[key] for p in securities])
            for key, value in cfg["limits"].items()
        }
        security_ref = typed(SecurityPolicyRef, cfg["security_policy_ref"])
        endpoint = runtime_private_endpoint(cfg["base_url"], row["purpose"], securities)
        policy = SecurityPolicy(
            private_endpoints=(endpoint,) if endpoint else (),
            ref=security_ref,
            allowed_base_urls=(cfg["base_url"],),
            limits=typed(Limits, effective_limits),
            denied_networks=tuple(sorted({n for p in securities for n in p.denied_networks})),
        )
        if (
            reference(next(r for r, _ in policies if str(r["id"]) == str(original.id)))
            != cfg["security_policy_ref"]
        ):
            raise ControlError("provider_policy_pin_mismatch")
        provider_ref = typed(
            ProviderRef,
            {
                "id": str(row["id"]),
                "version": row["version"],
                "sha256": row["config_sha256"],
                "environment": row["environment"],
            },
        )
        binding = {
            "credential_id": str(encrypted["id"]),
            "provider_key": str(row["provider_key"]),
            "purpose": row["purpose"],
            "base_url": cfg["base_url"],
            "environment": row["environment"],
            "format": 1,
        }
        secret = self.keys.decrypt(encrypted, binding)
        credentials = Credentials(
            UUID(str(encrypted["id"])),
            provider_ref,
            row["purpose"],
            cfg["base_url"],
            SecretStr(secret["bearer"]) if secret["bearer"] is not None else None,
            SecretStr(secret["vendor"]) if secret["vendor"] is not None else None,
        )
        space = None
        if row["purpose"] == "EMBEDDING":
            registry = context["embedding_registry"]
            if (
                not registry
                or registry["id"] != row["embedding_space_id"]
                or registry["id"] != cfg["embedding_space_id"]
                or registry["model_name"] != cfg["model"]
                or registry["dimensions"] != cfg["dimensions"]
            ):
                raise ControlError("embedding_registry_mismatch")
            # Lossless namespace identity for the existing immutable text-key registry.
            # This probe reference is NOT an attestation of semantic-space equivalence.
            identity = {
                k: registry[k] for k in ("id", "provider", "model_name", "dimensions", "config")
            }
            space = VersionRef(
                id=uuid5(NAMESPACE_URL, "iterprep:embedding-registry-v1:" + registry["id"]),
                version=1,
                sha256=sha(identity),
                environment=row["environment"],
            )
        spec = ProviderSpec(
            ref=provider_ref,
            security_ref=security_ref,
            credential_id=credentials.id,
            purpose=row["purpose"],
            adapter=cfg["adapter"],
            profile=cfg["profile"],
            bearer_mode=cfg["bearer_mode"],
            base_url=cfg["base_url"],
            model=cfg["model"],
            dimensions=cfg.get("dimensions"),
            dimensions_mode=cfg.get("dimensions_mode"),
            embedding_space=embedding_space if embedding_space is not None else space,
            chat_token_parameter=cfg.get("chat_token_parameter"),
        )
        credentials.headers(spec)
        left = (min(instant(job["lease_until"]), deadline) - now).total_seconds()
        if left <= 0:
            raise ControlError("stale_provider_lease")
        if budget is None:
            budget = CallBudget(
                ref=typed(BudgetPolicyRef, job["pins"]["budget"]),
                timeout_seconds=min(300.0, left),
                max_output_tokens=PROBE_MAX_OUTPUT_TOKENS,
            )
        return Resolved(
            spec,
            credentials,
            policy,
            budget,
            tuple(sorted((str(r["id"]), r["sha256"]) for r, _ in policies)),
            UUID(str(call["id"])),
        )

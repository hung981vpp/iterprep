"""Purpose-specific managed-call validation over the accepted A1/A3 binding factory."""

import json
from datetime import timedelta

from app.agents.provider_configuration.crypto import ControlError, canonical, sha
from app.agents.provider_configuration.policies import permits_provider
from app.agents.provider_runtime.resolver import instant, reference, runtime_private_endpoint, typed
from app.agents.provider_transport.contracts import BudgetPolicyRef, CallBudget, Limits, VersionRef

from .contracts import SpaceContract


class ManagedResolution:
    def __init__(self, resolver):
        self.resolver = resolver

    def guards(self, context):
        try:
            return self._guards(context)
        except (ValueError, KeyError, TypeError, StopIteration):
            raise ControlError("managed_pin_mismatch") from None

    def _guards(self, context):
        row, job, guards = context["provider"], context["job"], context["guards"]
        cfg = json.loads(row["canonical_config"])
        if canonical(cfg).decode() != row["canonical_config"] or sha(cfg) != row["config_sha256"]:
            raise ControlError("managed_pin_mismatch")
        if cfg != row["config"] or row["state"] != "VERIFIED":
            raise ControlError("managed_provider_unavailable")
        for key in ("id", "provider_key", "environment", "purpose", "credential_id"):
            if str(cfg[key]) != str(row[key]):
                raise ControlError("managed_pin_mismatch")
        now = instant(context["now"]).timestamp()
        end = instant(job["deadline_at"])
        start = instant(job["created_at"])
        actor, permit_id = str(context["actor"]), str(context["permit_id"])
        policies = []
        for proof in guards.get("verification_policies", []):
            self.resolver.trust.check_row(proof)
        for proof in guards.get("lineage_policies", []):
            self.resolver.trust.check_row(proof, require_current=False)
        for r in guards["security"] + guards["budgets"]:
            policy = self.resolver.trust.check_row(r, require_current=False)
            if not policy.valid_from <= now or policy.valid_until < end.timestamp():
                raise ControlError("managed_policy_deadline")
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
            else:
                if (
                    policy.budget_class != context["class"]
                    or end > start + timedelta(seconds=policy.deadline_seconds)
                    or policy.unit_definition_id
                    != {
                        "INGESTION": "BOUNDED_EMBED_BATCH_V1",
                        "AI_EXECUTION": "BOUNDED_MANAGED_CALL_V1",
                    }[context["class"]]
                ):
                    raise ControlError("managed_budget_incompatible")
                permit = next(p for p in policy.permits if str(p.id) == permit_id)
                if (
                    str(permit.provider_id) != str(row["id"])
                    or permit.candidate_sha256 != row["config_sha256"]
                    or permit.environment != row["environment"]
                    or permit.purpose != row["purpose"]
                    or permit.model != cfg["model"]
                    or actor not in map(str, permit.actor_scope.actor_ids)
                    or not permit.valid_from <= now
                    or permit.expires_at < end.timestamp()
                    or permit.unit_definition_id != policy.unit_definition_id
                ):
                    raise ControlError("managed_permit_incompatible")
            policies.append((r, policy))
        runtime_private_endpoint(
            cfg["base_url"], row["purpose"], [p for _, p in policies if p.kind == "SECURITY"]
        )
        return policies

    def resolve(self, context, *, max_output_tokens=512):
        policies = self.guards(context)
        try:
            call, job, row = context["call"], context["job"], context["provider"]
            now = instant(context["now"])
            if (
                str(context["credential"]["id"]) != str(row["credential_id"])
                or str(call["budget_id"]) != str(context["budget_id"])
                or str(call["security_id"]) != str(context["security_id"])
                or call["status"] != "AUTHORIZED"
                or call["finished_at"] is not None
                or str(call["actor_id"]) != str(context["actor"])
                or str(call["provider_id"]) != str(row["id"])
                or call["environment"] != row["environment"]
                or call["budget_class"] != context["class"]
                or str(call["lease_token"]) != str(job["lease_token"])
                or str(
                    call["admin_job_id"] if context["class"] == "INGESTION" else call["ai_run_id"]
                )
                != str(job["id"])
                or call["evidence_class"] != self.resolver.factory.evidence_class
                or instant(call["deadline_at"])
                != min(instant(job["lease_until"]), instant(job["deadline_at"]))
                or instant(call["deadline_at"]) <= now
            ):
                raise ControlError("managed_call_mismatch")
            budget = next(r for r, p in policies if str(r["id"]) == str(context["budget_id"]))
            space = None
            if row["purpose"] == "EMBEDDING":
                registry = context["embedding_registry"]
                contract = SpaceContract.model_validate(registry["config"]["semantic_space"])
                if (
                    registry["id"] != row["embedding_space_id"]
                    or contract.dimensions != registry["dimensions"]
                ):
                    raise ControlError("managed_space_mismatch")
                space = typed(VersionRef, context["space_ref"])
            return self.resolver.bind(
                context,
                policies,
                budget=CallBudget(
                    ref=typed(BudgetPolicyRef, reference(budget)),
                    timeout_seconds=(instant(call["deadline_at"]) - now).total_seconds(),
                    max_output_tokens=max_output_tokens,
                ),
                embedding_space=space,
            )
        except (ValueError, KeyError, TypeError, StopIteration):
            raise ControlError("managed_pin_mismatch") from None

"""Existing graph Provider port over separately admitted immutable purpose bindings.

A3 supplies the facade/guard contract. A4 owns concrete learner index admission;
there is no operational-v2 authorization default or fallback in this module.
"""

import json
import time
from typing import Protocol
from uuid import UUID

from app.agents.provider import ProviderError
from app.agents.provider_transport.contracts import CallBudget

from .contracts import JobLease


class RuntimeAdmission(Protocol):
    def authorize(self, actor, claimed, pins, purpose):
        """Commit shared resource/lease/policy authorization and return exact Resolved."""
        ...

    def complete(self, actor, claimed, purpose, resolved, *, usage, request_id, succeeded):
        """Settle only the exact authorized call; unknown usage stays charged on failure."""
        ...


class PinnedProviderFacade:
    def __init__(self, actor, claimed, pins, admission: RuntimeAdmission, factory):
        if type(actor) is not UUID:
            raise ProviderError("provider_owner_required")
        self.actor = actor
        self.claimed = JobLease.model_validate_json(
            json.dumps({k: str(claimed[k]) for k in ("id", "lease_token")})
        )
        self.pins, self.admission, self.factory = pins, admission, factory

    def port(self, purpose, model, timeout, max_tokens=None, dimensions=None):
        started = time.monotonic()
        resolved = self.admission.authorize(self.actor, self.claimed, self.pins, purpose)
        binding = self.pins.generation if purpose == "GENERATION" else self.pins.embedding
        if (
            resolved.spec.ref != binding.provider
            or resolved.spec.security_ref != binding.security
            or resolved.spec.credential_id != binding.credential_id
            or resolved.spec.purpose != purpose
            or resolved.budget.ref != self.pins.budget
            or resolved.spec.model != model
            or purpose == "EMBEDDING"
            and (
                resolved.spec.embedding_space != self.pins.embedding_space
                or resolved.spec.dimensions != dimensions
            )
        ):
            raise ProviderError("provider_pin_mismatch")
        if type(timeout) not in (int, float) or not 0 < timeout <= resolved.budget.timeout_seconds:
            raise ProviderError("provider_budget_mismatch")
        if max_tokens is not None and (
            type(max_tokens) is not int or not 1 <= max_tokens <= resolved.budget.max_output_tokens
        ):
            raise ProviderError("provider_budget_mismatch")
        adapter = self.factory.create(resolved)
        left = min(timeout, resolved.budget.timeout_seconds) - (time.monotonic() - started)
        if left <= 0:
            raise ProviderError("provider_timeout")
        return (
            adapter,
            resolved,
            CallBudget(
                ref=resolved.budget.ref,
                timeout_seconds=left,
                max_output_tokens=max_tokens
                if max_tokens is not None
                else resolved.budget.max_output_tokens,
            ),
        )

    def generate(self, payload, *, kind, model, max_tokens, timeout):
        adapter, resolved, budget = self.port("GENERATION", model, timeout, max_tokens=max_tokens)
        return self.execute(
            "GENERATION", resolved, lambda: adapter.generate(payload, kind=kind, budget=budget)
        )

    def embed(self, texts, *, model, dimensions, timeout):
        adapter, resolved, budget = self.port("EMBEDDING", model, timeout, dimensions=dimensions)
        value = self.execute(
            "EMBEDDING", resolved, lambda: adapter.embed(tuple(texts), budget=budget)
        )
        return [list(v) for v in value.vectors], value.usage

    def execute(self, purpose, resolved, operation):
        try:
            value = operation()
        except ProviderError as error:
            self.admission.complete(
                self.actor,
                self.claimed,
                purpose,
                resolved,
                usage=error.usage,
                request_id=getattr(error, "request_id", None),
                succeeded=False,
            )
            raise
        self.admission.complete(
            self.actor,
            self.claimed,
            purpose,
            resolved,
            usage=value.usage,
            request_id=value.request_id,
            succeeded=True,
        )
        return value

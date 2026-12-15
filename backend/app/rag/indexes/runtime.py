"""Lease-bound managed learner execution and derived retrieval, no ambient provider fallback."""

from psycopg.types.json import Jsonb

from app.agents.provider import ProviderError
from app.agents.provider_runtime.contracts import ExecutionPins
from app.agents.provider_runtime.resolver import typed
from app.rag.pipeline import checksum, pgvector
from app.rag.service import RAGError

from .config import graph_policy
from .resolution import ManagedResolution
from .service import IndexService
from .vectors import canonical_vector


class ManagedAdmission:
    def __init__(self, database, resolver, ai_service):
        self.service = IndexService(database, "")
        self.resolver, self.ai = resolver, ai_service
        self.resolution = ManagedResolution(resolver)

    def command(self, c, command, data):
        return c.execute(
            "select app_private.rag_ai(%s,%s) as result",
            (
                command,
                Jsonb(data),
            ),
        ).fetchone()["result"]

    def authorize(self, actor, lease, pins, purpose):
        with self.service.transaction(actor) as c:
            self.ai.authorize(c)
            self.ai.fences(c)
            c.execute("select pg_advisory_xact_lock(247,10)")
            row = c.execute(
                "select * from app_private.ai_runs where id=%s for update", (lease.id,)
            ).fetchone()
            self.ai.check_lease(c, row, lease.model_dump(mode="json"))
            self.ai.validate_pinned(c, actor, row)
            if typed(ExecutionPins, row["provider_execution_pins"]) != pins:
                raise ProviderError("provider_pin_mismatch")
            context = self.command(
                c,
                "AUTHORIZE",
                {
                    "id": str(lease.id),
                    "lease_token": str(lease.lease_token),
                    "purpose": purpose,
                    "evidence_class": self.resolver.factory.evidence_class,
                },
            )
            return self.resolution.resolve(
                context,
                max_output_tokens=graph_policy(row["model_config"]["policy"]).max_output_tokens,
            )

    def complete(self, actor, lease, purpose, resolved, *, usage, request_id, succeeded):
        ident = {
            "id": str(lease.id),
            "lease_token": str(lease.lease_token),
            "purpose": purpose,
            "call_id": str(resolved.call_id),
            "usage": usage or {"usage_known": False},
        }
        if not succeeded:
            with self.service.transaction(actor) as c:
                self.ai.fences(c)
                self.command(c, "SETTLE_FAILED", ident)
            return
        try:
            with self.service.transaction(actor) as c:
                self.ai.fences(c)
                c.execute("select pg_advisory_xact_lock(247,10)")
                row = c.execute(
                    "select * from app_private.ai_runs where id=%s for update", (lease.id,)
                ).fetchone()
                self.ai.check_lease(c, row, lease.model_dump(mode="json"))
                self.ai.validate_pinned(c, actor, row)
                context = self.command(c, "INSPECT", ident)
                current = self.resolution.resolve(
                    context, max_output_tokens=resolved.budget.max_output_tokens
                )
                if current.spec != resolved.spec or current.call_id != resolved.call_id:
                    raise ProviderError("provider_pin_mismatch")
                self.command(c, "SETTLE", ident)
        except Exception:
            # Record known/unknown usage only; never convert a rejected result to success.
            # Database/lease/audit errors still propagate and cannot partially commit a result.
            with self.service.transaction(actor) as c:
                self.ai.fences(c)
                self.command(c, "SETTLE_FAILED", ident)
            raise


class DerivedRetrieval:
    def __init__(self, ai, claimed, provider):
        self.ai, self.claimed, self.provider = ai, claimed, provider

    def retrieve(self, user, context, skill, query, policy):
        if skill not in context["skills"] or len(query) > policy.max_input_chars:
            raise RAGError("retrieval_scope_invalid")
        with self.ai.db.transaction(user, read_only=True) as c:
            row = c.execute(
                "select * from app_private.ai_runs where id=%s", (self.claimed["id"],)
            ).fetchone()
            self.ai.check_lease(c, row, self.claimed)
            self.ai.validate_pinned(c, user, row)
        vectors, usage = self.provider.embed(
            [query],
            model=policy.embedding_model,
            dimensions=policy.dimensions,
            timeout=policy.timeout_seconds,
        )
        values, _ = canonical_vector(vectors[0], policy.dimensions)
        with self.ai.db.transaction(user, read_only=True) as c:
            row = c.execute(
                "select * from app_private.ai_runs where id=%s", (self.claimed["id"],)
            ).fetchone()
            self.ai.validate_pinned(c, user, row)
            found = c.execute(
                "select app_private.rag_retrieve(%s,%s,%s,%s::extensions.vector) as result",
                (self.claimed["id"], self.claimed["lease_token"], skill, pgvector(values)),
            ).fetchone()["result"]
        for source in found:
            if checksum(source["text_body"].encode()) != source["text_hash"]:
                raise RAGError("retrieval_hash_invalid")
        return found, usage

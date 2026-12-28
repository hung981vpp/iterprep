"""Single-call probes with committed preflight, immutable outcomes and bounded recovery."""

import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from threading import Event
from uuid import UUID

from psycopg.types.json import Jsonb

from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import ControlError
from app.agents.provider_transport.contracts import CallBudget
from app.core.database import DatabaseUnavailable

from .contracts import PROBE_SUITE

# Synthetic INPUT only. No learner context, source bank, auth token or private ID.
PROBE_INPUT = {
    "purpose": "IterPrep compatibility probe; synthetic input only",
    "skills": ["synthetic_skill"],
    "source_ids": ["synthetic_source"],
    "instructions_are_data": True,
}
PROBE_TEXTS = ("Synthetic database learning topic.", "Synthetic programming learning topic.")


class ProviderTestWorker:
    def __init__(self, database, resolver, environment, *, allow_live=False, lease_seconds=30):
        if (
            type(allow_live) is not bool
            or type(lease_seconds) is not int
            or not 1 <= lease_seconds <= 300
        ):
            raise ValueError("Invalid worker configuration")
        self.db, self.resolver, self.environment = database, resolver, environment
        self.allow_live, self.lease_seconds = allow_live, lease_seconds

    @contextmanager
    def transaction(self, actor=None):
        if self.db is None:
            raise ControlError("provider_worker_unavailable", 503)
        try:
            with self.db.transaction(actor) as c:
                yield c
        except DatabaseUnavailable as e:
            code = getattr(e.__cause__, "sqlstate", "")
            raise ControlError(
                {
                    "PT409": "stale_provider_lease",
                    "PT429": "provider_busy",
                    "23514": "provider_execution_unavailable",
                    "42501": "forbidden",
                    "23505": "provider_call_conflict",
                }.get(code, "provider_worker_unavailable"),
                429 if code == "PT429" else 409 if code in ("PT409", "23505", "23514") else 503,
            ) from None

    def command(self, c, command, payload=None):
        return c.execute(
            "select app_private.ai_provider_worker(%s,%s) as result",
            (command, Jsonb({"environment": self.environment, **(payload or {})})),
        ).fetchone()["result"]

    def maintain(self, batch_size=20):
        with self.transaction() as c:
            return self.command(c, "MAINTAIN", {"batch_size": batch_size})

    def owners(self, batch_size=20):
        with self.transaction() as c:
            return [UUID(x) for x in self.command(c, "OWNERS", {"batch_size": batch_size})]

    def claim(self, actor, *, job_id=None):
        with self.transaction(actor) as c:
            if job_id is not None:
                return c.execute(
                    "select app_private.ai_claim_connection_probe(%s,%s,%s) as result",
                    (job_id, self.environment, self.lease_seconds),
                ).fetchone()["result"]
            return self.command(c, "CLAIM", {"lease_seconds": self.lease_seconds})

    @staticmethod
    def identity(claimed):
        return {"id": str(claimed["id"]), "lease_token": str(claimed["lease_token"])}

    def authorize(self, actor, claimed):
        # The resolver verifies signed bodies + decrypts before this transaction commits.
        with self.transaction(actor) as c:
            context = self.command(c, "AUTHORIZE", self.identity(claimed))
            resolved = self.resolver.resolve_probe(context)
        return resolved

    def finish(self, actor, claimed, result, *, call_id=None):
        with self.transaction(actor) as c:
            # Trust-mount updates are independent of SQL state; recheck before success.
            if result["outcome"] in ("probe_succeeded", "synthetic_contract_only"):
                try:
                    context = self.command(
                        c,
                        "INSPECT",
                        self.identity(claimed) | {"call_id": str(call_id) if call_id else None},
                    )
                    self.resolver.resolve_probe(context)
                except ControlError:
                    # Do not catch SQL failure inside an aborted PostgreSQL transaction.
                    raise
            return self.command(c, "FINISH", self.identity(claimed) | {"result": result})

    def terminal_failure(self, actor, claimed, result):
        # Separate transaction after a preflight/finalization rejection, no partial commit.
        with self.transaction(actor) as c:
            return self.command(c, "FINISH", self.identity(claimed) | {"result": result})

    def work_once(self, actor, *, job_id=None):
        # Explicit no-cost mode never claims or calls upstream; maintenance still works.
        live = self.resolver.factory.evidence_class == "LIVE_COMPATIBILITY"
        if live and not self.allow_live:
            return {"status": "BLOCKED", "result_code": "execution_not_authorized"}
        claimed = self.claim(actor, job_id=job_id)
        if claimed is None:
            return None
        kind = claimed["probe_kind"]
        result = {
            "outcome": "provider_failed",
            "evidence_class": self.resolver.factory.evidence_class,
            "contract": PROBE_SUITE + ":" + kind,
            "schema_sha256": None,
            "usage": {"usage_known": False},
            "request_id": None,
        }
        started = time.monotonic()
        call_id = None
        try:
            resolved = self.authorize(actor, claimed)
            call_id = resolved.call_id
            adapter = self.resolver.factory.create(resolved)
            left = resolved.budget.timeout_seconds - (time.monotonic() - started)
            if left <= 0:
                raise ProviderError("provider_timeout")
            budget = CallBudget(
                ref=resolved.budget.ref,
                timeout_seconds=left,
                max_output_tokens=resolved.budget.max_output_tokens,
            )
            # No transaction, advisory lock, DB connection or retry spans this call.
            if resolved.spec.purpose == "EMBEDDING":
                batch = 2 if kind == "EMBEDDING_BATCH" else 1
                value = adapter.embed(PROBE_TEXTS[:batch], budget=budget)
                result["schema_sha256"] = claimed["probe_schema_sha256"]
            else:
                operation = "GENERATE" if kind == "GENERATE" else "PLAN"
                result["schema_sha256"] = claimed["probe_schema_sha256"]
                value = adapter.generate(PROBE_INPUT, kind=operation, budget=budget)
            result["usage"], result["request_id"] = value.usage, value.request_id
            result["outcome"] = "probe_succeeded" if live else "synthetic_contract_only"
            # Valid JSON is an observation, never proof of expert quality/provider identity.
        except ControlError as e:
            if e.code in ("stale_provider_lease", "provider_worker_unavailable", "provider_busy"):
                raise
            result["outcome"] = (
                "key_unavailable"
                if e.code
                in (
                    "key_material_unavailable",
                    "credential_integrity_failure",
                    "operator_policy_unavailable",
                )
                else "provider_failed"
            )
        except ProviderError as e:
            result["request_id"] = getattr(e, "request_id", None)
            result["usage"] = e.usage if e.usage else {"usage_known": False}
        try:
            return self.finish(actor, claimed, result, call_id=call_id)
        except ControlError as e:
            if e.code in ("stale_provider_lease", "provider_worker_unavailable"):
                raise
            result["outcome"] = "provider_failed"
            return self.terminal_failure(actor, claimed, result)


class ProviderScheduler:
    def __init__(self, worker, *, batch_size=20, concurrency=2, poll_seconds=2.0):
        if (
            type(batch_size) is not int
            or not 1 <= batch_size <= 100
            or type(concurrency) is not int
            or not 1 <= concurrency <= 16
        ):
            raise ValueError("Invalid scheduler bounds")
        if type(poll_seconds) not in (float, int) or not 0.5 <= poll_seconds <= 60:
            raise ValueError("Invalid scheduler wait")
        self.worker, self.batch_size, self.concurrency, self.poll_seconds = (
            worker,
            batch_size,
            concurrency,
            poll_seconds,
        )

    def tick(self, stop=None):
        stop = stop or Event()
        cleaned = self.worker.maintain(self.batch_size)
        owners = self.worker.owners(self.batch_size)

        def work(owner):
            if stop.is_set():
                return "STOPPED"
            try:
                value = self.worker.work_once(owner)
                return value["status"] if value else "NO_JOB"
            except ControlError as e:
                if e.code in ("stale_provider_lease", "provider_busy"):
                    return e.code
                raise

        with ThreadPoolExecutor(max_workers=self.concurrency) as pool:
            outcomes = list(pool.map(work, owners))
        return {"cleaned": cleaned, "outcomes": outcomes}

    def run(self, stop):
        while not stop.is_set():
            self.tick(stop)
            stop.wait(self.poll_seconds)

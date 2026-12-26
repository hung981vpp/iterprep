"""Coordinate existing, independently authorized probes and guarded activation.

This worker cannot sign policies, issue permits, approve capabilities or create
application/RAG configuration. Missing operator authority is an explicit failure.
Only synthetic probe INPUT is sent; no learner data is used for connection setup.
"""

from uuid import UUID, uuid5

from psycopg.types.json import Jsonb

from app.agents.provider_runtime.contracts import PROBE_UNIT
from app.core.database import DatabaseUnavailable

from .contracts import ImpactMutation, TestRequest, VerificationRequest
from .crypto import ControlError
from .policies import validate_test_policy
from .service import ref


class ConnectionSetupWorker:
    def __init__(self, database, service, probes):
        self.database, self.service, self.probes = database, service, probes
        self.environment = service.environment

    def command(self, command, request=None, **payload):
        body = {"environment": self.environment, **payload}
        if request:
            body.update(id=str(request["id"]), lease_token=str(request["lease_token"]))
        try:
            with self.database.transaction(None) as c:
                return c.execute(
                    "select app_private.ai_connection_setup(%s,%s) as r", (command, Jsonb(body))
                ).fetchone()["r"]
        except DatabaseUnavailable:
            raise ControlError("setup_worker_unavailable", 503) from None

    def checkpoint(self, request, phase):
        self.command("CHECKPOINT", request, phase=phase)

    @staticmethod
    def key(request, step):
        return uuid5(UUID(str(request["id"])), step)

    def existing_checks(self, actor, provider):
        # Reuse actual recent observations instead of paying again when the only
        # missing prerequisite was an operator acceptance or application config.
        with self.service.transaction(actor) as c:
            rows = c.execute(
                "select id,probe_kind from app_private.ai_admin_jobs where actor_id=%s "
                "and environment=%s and provider_id=%s and pins->>'provider_hash'=%s "
                "and pins->>'credential_id'=%s and kind='PROVIDER_TEST' and status='SUCCEEDED' "
                "and result_code='probe_succeeded' and provider_calls=1 "
                "and finished_at>clock_timestamp()-interval '1 hour' "
                "order by finished_at desc,id desc limit 100",
                (
                    actor,
                    self.environment,
                    provider["id"],
                    provider["config_sha256"],
                    str(provider["credential_id"]),
                ),
            ).fetchall()
        result = {}
        for row in rows:
            result.setdefault(row["probe_kind"], str(row["id"]))
        return result

    def test_request(self, actor, provider, kind):
        with self.service.transaction(actor) as c:
            heads = self.service.heads(c)
            if not heads or not heads["test_budget_id"]:
                raise ControlError("setup_test_authorization_missing")
            row, budget = self.service.policy(c, heads["test_budget_id"], "BUDGET")
            if budget.unit_definition_id != PROBE_UNIT:
                raise ControlError("setup_test_authorization_missing")
            seconds = min(90, budget.deadline_seconds)
            start, deadline = self.service.proposed_deadline(c, seconds)
            for permit in budget.permits:
                try:
                    validate_test_policy(budget, provider, actor, permit.id, 1, start, deadline)
                except ControlError:
                    continue
                return TestRequest(
                    probe_kind=kind,
                    budget_policy_id=row["id"],
                    permit_id=permit.id,
                    reservation_units=1,
                    deadline_seconds=seconds,
                    reason="ADMIN CHECK AND ENABLE",
                )
        raise ControlError("setup_test_authorization_missing")

    def verify(self, request, provider):
        actor, identity = UUID(str(request["actor_id"])), UUID(str(provider["id"]))
        with self.service.transaction(actor) as c:
            try:
                self.service.verification(c, identity)
                return
            except ControlError as error:
                if error.code != "provider_verification_missing":
                    raise
        kinds = (
            ("PLAN", "GENERATE")
            if provider["purpose"] == "GENERATION"
            else ("EMBEDDING_SINGLE", "EMBEDDING_BATCH")
        )
        self.checkpoint(request, "TESTING")
        checks = self.existing_checks(actor, provider)
        for kind in kinds:
            if kind in checks:
                continue
            body = self.test_request(actor, provider, kind)
            self.checkpoint(request, "TESTING")
            job = self.service.mutate(
                actor, "QUEUE_TEST", self.key(request, kind), body, identity=identity
            )
            outcome = self.probes.work_once(actor, job_id=UUID(str(job["id"])))
            # A synthetically successful contract is deliberately not accepted.
            if (
                not outcome
                or outcome.get("status") != "SUCCEEDED"
                or outcome.get("result_code") != "probe_succeeded"
            ):
                raise ControlError("setup_api_check_failed")
            checks[kind] = str(job["id"])
        self.checkpoint(request, "VERIFYING")
        with self.service.transaction(actor) as c:
            heads = self.service.heads(c)
            row, security = self.service.policy(c, heads["security_id"], "SECURITY")
            now = c.execute("select extract(epoch from clock_timestamp()) as t").fetchone()["t"]
            acceptance = next(
                (
                    a
                    for a in security.provider_acceptances
                    if (
                        str(a.provider.id) == str(identity)
                        and a.provider.sha256 == provider["config_sha256"]
                        and str(a.credential_id) == str(provider["credential_id"])
                        and actor in a.actor_scope.actor_ids
                        and a.valid_from <= now < a.valid_until
                        and {k: str(v) for k, v in a.checks.items()}
                        == {k: checks[k] for k in kinds}
                    )
                ),
                None,
            )
            if acceptance is None:
                raise ControlError("setup_acceptance_missing")
            body = VerificationRequest.model_validate_json(
                __import__("json").dumps(
                    {
                        "security_policy_ref": ref(row),
                        "acceptance_id": str(acceptance.id),
                        "reason": "ADMIN CHECK AND ENABLE",
                    }
                )
            )
        self.service.mutate(
            actor, "VERIFY_PROVIDER", self.key(request, "verify"), body, identity=identity
        )

    def activate(self, request, provider):
        actor = UUID(str(request["actor_id"]))
        self.checkpoint(request, "ACTIVATING")
        with self.service.transaction(actor) as c:
            candidates = c.execute(
                "select id,status from app_private.operation_configs where ai_environment=%s "
                "and status in ('DRAFT','ACTIVE') and %s in "
                "(ai_generation_provider_id,ai_embedding_provider_id) "
                "order by (status='ACTIVE') desc,created_at desc,id desc limit 100",
                (self.environment, provider["id"]),
            ).fetchall()
            eligible = []
            for candidate in candidates:
                try:
                    self.service.activation(c, candidate["id"])
                except ControlError:
                    continue
                eligible.append(candidate)
            if not eligible:
                raise ControlError("setup_application_config_missing")
            # Never silently choose between competing eligible drafts.
            active = next((x for x in eligible if x["status"] == "ACTIVE"), None)
            if active:
                return str(active["id"])
            if len(eligible) != 1:
                raise ControlError("setup_application_config_ambiguous")
            identity = eligible[0]["id"]
        impact = self.service.impact(actor, "ACTIVATE", identity)
        if impact["etag"] != f"operation-head:{request['operation_epoch']}":
            raise ControlError("setup_configuration_changed")
        result = self.service.mutate(
            actor,
            "ACTIVATE_CONFIG",
            self.key(request, "activate"),
            ImpactMutation(
                confirmation_token=impact["confirmation_token"],
                acknowledged_maximum=impact["counts"]["total"],
                reason="ADMIN CHECK AND ENABLE",
            ),
            identity=identity,
            if_match=impact["etag"],
        )
        if result.get("status") != "ACTIVE":
            raise ControlError("setup_activation_failed")
        return str(identity)

    def work_once(self):
        # Do not even claim work without explicit live execution authorization.
        if (
            not self.probes.allow_live
            or self.probes.resolver.factory.evidence_class != "LIVE_COMPATIBILITY"
        ):
            return {"status": "BLOCKED", "result_code": "execution_not_authorized"}
        request = self.command("CLAIM")
        if request is None:
            return None
        try:
            self.checkpoint(request, "PREPARING")
            actor = UUID(str(request["actor_id"]))
            with self.service.transaction(actor) as c:
                provider = self.service.provider(c, request["provider_id"])
                if provider["config"].get("data_scope", "OPERATIONAL") != "OPERATIONAL":
                    raise ControlError("setup_operational_provider_required")
            self.verify(request, provider)
            config = self.activate(request, provider)
            return self.command(
                "FINISH",
                request,
                status="SUCCEEDED",
                result_code="setup_enabled",
                active_config_id=config,
            )
        except ControlError as error:
            allowed = {
                "setup_test_authorization_missing",
                "setup_api_check_failed",
                "setup_acceptance_missing",
                "setup_application_config_missing",
                "setup_application_config_ambiguous",
                "setup_configuration_changed",
                "setup_activation_failed",
                "setup_operational_provider_required",
            }
            code = error.code if error.code in allowed else "setup_not_completed"
            return self.command("FINISH", request, status="FAILED", result_code=code)

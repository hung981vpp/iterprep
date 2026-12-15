"""PostgreSQL queue/lease orchestration. External calls never hold a DB transaction."""

from datetime import timedelta
from uuid import uuid4

from psycopg.types.json import Jsonb

from app.agents.contracts import JobDTO
from app.agents.graph import AgentGraph
from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import ControlError
from app.agents.validation import content_hash, validate_output
from app.assessment.repository import digest, timestamp
from app.core.database import DatabaseUnavailable
from app.learning.context import ContextError, build_job_context
from app.rag.indexes.config import ManagedConfig, graph_policy
from app.rag.service import RAGError, Retrieval


class AIError(Exception):
    def __init__(self, code, status=409):
        self.code, self.status = code, status
        super().__init__(code)


class AIService:
    def __init__(self, database, provider, *, allow_test=False, retrieval=None, resolver=None):
        self.db, self.provider, self.allow_test = database, provider, allow_test
        self.resolver = resolver
        self.retrieval = retrieval or Retrieval(database, provider)

    @staticmethod
    def authorize(c):
        if not c.execute("select app_private.has_app_role('learner') as ok").fetchone()["ok"]:
            raise AIError("forbidden", 403)

    def policy(self, c, *, historical=False):
        row = c.execute(
            "select id,version,settings from app_private.operation_configs where status='ACTIVE'"
        ).fetchone()
        if not row:
            raise AIError("ai_configuration_missing")
        if row["settings"].get("ai_agent", {}).get("version") == "ai-v2":
            from app.agents.provider_configuration.crypto import ControlError

            try:
                managed = ManagedConfig.model_validate_json(
                    __import__("json").dumps(row["settings"]["ai_agent"])
                )
                if self.resolver is None:
                    raise AIError("managed_provider_unavailable")
                if managed.policy.purpose == "TEST" and not self.allow_test:
                    raise AIError("test_configuration")
                scope = self.managed_scope(c, row["id"], historical=historical)
                if (
                    managed.runtime_status != "VERIFIED_V1"
                    and not historical
                    and managed.policy.purpose != "TEST"
                ):
                    raise AIError("ai_v2_live_acceptance_required")
                for proof in scope.get("verification_policies", []):
                    self.resolver.trust.check_row(proof, require_current=not historical)
                for proof in scope.get("lineage_policies", []):
                    self.resolver.trust.check_row(proof, require_current=False)
                # Verify signed policy/trust refs independently of the SQL registry.
                heads = None if historical else scope["heads"]
                refs = (
                    (
                        (scope["generation"]["security_id"], "SECURITY"),
                        (scope["embedding"]["security_id"], "SECURITY"),
                    )
                    if historical
                    else (
                        (scope["budget"]["id"], "BUDGET"),
                        (heads["security_id"], "SECURITY"),
                        (heads["execution_budget_id"], "BUDGET"),
                    )
                )
                for identity, kind in refs:
                    guard = (
                        next(r for r in scope["security_policies"] if str(r["id"]) == str(identity))
                        if historical
                        else c.execute(
                            "select app_private.rag_policy(%s,%s) as result", (kind, identity)
                        ).fetchone()["result"]
                    )
                    self.resolver.trust.check_row(guard, require_current=not historical)
                return row, managed.policy
            except (ValueError, KeyError, TypeError, StopIteration, ControlError):
                raise AIError("managed_configuration_invalid") from None
        try:
            p = graph_policy(row["settings"]["ai_agent"])
        except (ValueError, KeyError, TypeError):
            raise AIError("ai_configuration_invalid") from None
        if p.purpose == "TEST" and not self.allow_test:
            raise AIError("ai_configuration_invalid")
        model = c.execute(
            "select * from app_private.embedding_models where id=%s", (p.embedding_id,)
        ).fetchone()
        if (
            not model
            or model["model_name"] != p.embedding_model
            or model["dimensions"] != p.dimensions
            or model["provider"] != ("fake" if p.purpose == "TEST" else "openai")
        ):
            raise AIError("embedding_registry_mismatch")
        return row, p

    @staticmethod
    def managed_scope(c, identity, *, historical=False):
        result = (
            c.execute("select app_private.rag_history_config(%s) as result", (identity,))
            if historical
            else c.execute(
                "select app_private.rag_ai(%s,%s) as result",
                ("CONFIG", Jsonb({"id": str(identity)})),
            )
        ).fetchone()["result"]
        if historical and result.get("unavailable") is True:
            raise AIError("managed_provenance_unavailable")
        return result

    @staticmethod
    def fences(c):
        # Global order: policy -> source -> evidence -> prerequisites -> run -> stem.
        # All are transaction-scoped; external execution holds none of these locks.
        for key in (9, 8, 5, 1):
            c.execute("select pg_advisory_xact_lock_shared(247,%s)", (key,))

    def validate_pinned(self, c, user, row, *, historical=False):
        data, config = row["request_data"], row["model_config"]
        cfg, policy = self.policy(c, historical=historical)
        if (
            str(cfg["id"]) != str(config["config_id"])
            or cfg["version"] != config["config_version"]
            or cfg["settings"].get("ai_agent") != config["policy"]
        ):
            raise ContextError("configuration_changed")
        if row.get("provider_execution_pins") is not None:
            from app.rag.indexes.pins import execution_pins

            scope = self.managed_scope(c, cfg["id"], historical=historical)
            expected = execution_pins(scope, policy, data["context_hash"]).model_dump(mode="json")
            if expected != row["provider_execution_pins"]:
                raise ContextError("provider_snapshot_changed")
            if not historical:
                from urllib.parse import urlsplit

                from app.agents.provider_runtime.resolver import runtime_private_endpoint

                for purpose, provider in (
                    ("GENERATION", scope["generation"]),
                    ("EMBEDDING", scope["embedding"]),
                ):
                    url = provider["config"]["base_url"]
                    if not urlsplit(url).hostname.endswith(".ts.net"):
                        continue
                    ids = {
                        provider["security_id"],
                        scope["heads"]["security_id"],
                        row["provider_reservation"]["guard_security_id"],
                    }
                    try:
                        policies = [
                            self.resolver.trust.check_row(
                                c.execute(
                                    "select app_private.rag_policy(%s,%s) as result",
                                    ("SECURITY", identity),
                                ).fetchone()["result"]
                            )
                            for identity in ids
                        ]
                        runtime_private_endpoint(url, purpose, policies)
                    except ControlError as error:
                        raise ContextError(error.code) from None
        current = build_job_context(c, user, data["request"])
        if (
            digest(current) != data["context_hash"]
            or digest(data["context"]) != data["context_hash"]
        ):
            raise ContextError("context_changed")
        return policy, current

    @staticmethod
    def validation_reason(error):
        return error.code if isinstance(error, AIError) else str(error)

    def reject(self, c, user, row, reason):
        failed = c.execute(
            "update app_private.ai_runs set status='FAILED',finished_at=clock_timestamp(),"
            "error_code=%s where id=%s returning *",
            (reason, row["id"]),
        ).fetchone()
        self.audit(c, user, row["id"], "ai.preflight_rejected", {"reason": reason})
        return self.dto(failed)

    def preflight(self, user, claimed):
        """Last short validation transaction before any embedding/generation call.

        Retirement after this commit cannot retract an external request; finalize
        independently rechecks under the same fences before accepting any result.
        """
        with self.db.transaction(user) as c:
            self.authorize(c)
            self.fences(c)
            row = c.execute(
                "select * from app_private.ai_runs where id=%s for update", (claimed["id"],)
            ).fetchone()
            self.check_lease(c, row, claimed)
            try:
                self.validate_pinned(c, user, row)
            except (ContextError, AIError) as error:
                return self.reject(c, user, row, self.validation_reason(error))
        return None

    @staticmethod
    def check_lease(c, row, claimed):
        now = timestamp(c.execute("select clock_timestamp() as now").fetchone()["now"])
        if (
            not row
            or row["status"] != "RUNNING"
            or str(row["lease_token"]) != str(claimed["lease_token"])
            or timestamp(row["lease_until"]) <= now
            or timestamp(row["deadline_at"]) <= now
        ):
            raise AIError("stale_ai_lease")

    @staticmethod
    def audit(c, user, identifier, action, metadata):
        c.execute(
            "insert into "
            "app_private.audit_events(actor_user_id,action,entity_type,en"
            "tity_id,details,outcome) "
            "values(%s,%s,'ai_run',%s,%s,'SUCCESS')",
            (user, action, identifier, Jsonb(metadata)),
        )

    @staticmethod
    def dto(row):
        result = None
        if row["result_ref"]:
            stored = row["result_ref"]
            if stored.get("type") == "PLAN_DRAFT":
                result = {"type": "PLAN_DRAFT", "status": "DRAFT", "draft": stored["draft"]}
            elif stored.get("type") == "QUESTION_CANDIDATE":
                result = {
                    "type": "QUESTION_CANDIDATE",
                    "status": "DRAFT",
                    "question_version_id": str(row["id"]),
                    "practice_ready": False,
                    "reason": "expert_quality_review_required",
                }
            elif stored.get("type") == "GENERAL_STUDY_RESOURCES":
                result = {k: stored[k] for k in ("type", "personalized", "source_ids")}
        return JobDTO(
            id=str(row["id"]),
            status=row["status"],
            kind=row["kind"],
            error_code=row["error_code"],
            result=result,
        )

    def create(self, user, request, key):
        raw = request.model_dump(
            mode="json",
            exclude={
                k
                for k in ("parent_plan_id", "task_id", "replaces_plan_id")
                if getattr(request, k, None) is None
            },
        )
        hashed = digest(raw)
        try:
            with self.db.transaction(user) as c:
                self.authorize(c)
                c.execute(
                    "select pg_advisory_xact_lock(hashtextextended(%s,82))", (str(user) + str(key),)
                )
                old = c.execute(
                    "select * from app_private.request_receipts where user_id=%s and "
                    "operation='ai.create' and idempotency_key=%s",
                    (user, key),
                ).fetchone()
                if old:
                    if old["request_hash"] != hashed:
                        raise AIError("idempotency_conflict")
                    return JobDTO.model_validate(old["response_meta"])
                if self.provider is None:
                    active = c.execute(
                        "select settings->'ai_agent'->>'version' as version "
                        "from app_private.operation_configs where status='ACTIVE'"
                    ).fetchone()
                    if self.resolver is None or not active or active["version"] != "ai-v2":
                        raise AIError("ai_provider_unavailable", 503)
                # Shared evidence fence protects context creation against evidence withdrawal.
                self.fences(c)
                context = build_job_context(c, user, raw)
                if raw["kind"] == "GENERATE" and raw["skill_id"] not in context["skills"]:
                    raise AIError("unknown_skill", 422)
                cfg, p = self.policy(c)
                identifier = uuid4()
                now = timestamp(c.execute("select clock_timestamp() as now").fetchone()["now"])
                pins, reservation = None, None
                if cfg["settings"]["ai_agent"]["version"] == "ai-v2":
                    from app.rag.indexes.pins import execution_pins

                    scope = self.managed_scope(c, cfg["id"])
                    pins = execution_pins(scope, p, digest(context)).model_dump(mode="json")
                    emb_units = 1 if raw["kind"] == "GENERATE" else len(context["skill_order"])
                    reservation = {
                        "environment": scope["operation"]["environment"],
                        "embedding_units": emb_units,
                        "generation_units": p.max_attempts,
                        "total_units": emb_units + p.max_attempts,
                        "generation_permit_id": cfg["settings"]["ai_agent"]["permits"][
                            "generation"
                        ],
                        "embedding_permit_id": cfg["settings"]["ai_agent"]["permits"]["embedding"],
                        "guard_security_id": scope["heads"]["security_id"],
                        "guard_budget_id": scope["heads"]["execution_budget_id"],
                    }
                row = c.execute(
                    """insert into app_private.ai_runs(id,goal_id,kind,request_data,
                    model_config,reserved_budget,deadline_at,provider_execution_pins,generation_provider_id,
                    embedding_provider_id,provider_budget_id,generation_check_id,embedding_check_id,
                    rag_index_id,embedding_equivalence_id,provider_reservation,created_at)
                    values(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) returning *""",
                    (
                        identifier,
                        raw["goal_id"],
                        raw["kind"],
                        Jsonb(
                            {"request": raw, "context": context, "context_hash": digest(context)}
                        ),
                        Jsonb(
                            {
                                "config_id": str(cfg["id"]),
                                "config_version": cfg["version"],
                                "policy": cfg["settings"]["ai_agent"],
                            }
                        ),
                        p.reservation_units,
                        now + timedelta(seconds=p.deadline_seconds),
                        Jsonb(pins) if pins else None,
                        pins["generation"]["provider"]["id"] if pins else None,
                        pins["embedding"]["provider"]["id"] if pins else None,
                        pins["budget"]["id"] if pins else None,
                        pins["generation"]["check_id"] if pins else None,
                        pins["embedding"]["check_id"] if pins else None,
                        pins["rag_index"]["id"] if pins else None,
                        pins["embedding_equivalence"]["id"]
                        if pins and pins["embedding_equivalence"]
                        else None,
                        Jsonb(reservation) if reservation else None,
                        now,
                    ),
                ).fetchone()
                dto = self.dto(row)
                c.execute(
                    "insert into "
                    "app_private.request_receipts(user_id,operation,idempotency_k"
                    "ey,request_hash,resource_id,response_meta) "
                    "values(%s,'ai.create',%s,%s,%s,%s)",
                    (user, key, hashed, identifier, Jsonb(dto.model_dump(mode="json"))),
                )
                self.audit(
                    c,
                    user,
                    identifier,
                    "ai.create",
                    {"kind": raw["kind"], "config_version": cfg["version"]},
                )
                return dto
        except ContextError as e:
            raise AIError(str(e)) from None
        except DatabaseUnavailable as e:
            cause = e.__cause__
            if (
                cause
                and getattr(cause, "sqlstate", None) == "23514"
                and any(x in str(cause).lower() for x in ("quota", "budget"))
            ):
                raise AIError("ai_budget_conflict", 429) from None
            raise

    def get(self, user, identifier):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            row = c.execute(
                "select * from app_private.ai_runs where id=%s", (identifier,)
            ).fetchone()
            if not row:
                raise AIError("ai_run_not_found", 404)
            if row["result_ref"]:
                try:
                    self.validate_pinned(c, user, row, historical=True)
                except (ContextError, AIError) as error:
                    return self.dto(
                        row | {"result_ref": None, "error_code": self.validation_reason(error)}
                    )
                for pin in row["result_ref"].get("sources", []):
                    if row.get("provider_execution_pins") is not None and not self.derived_pin(
                        c, row, pin
                    ):
                        row = row | {"result_ref": None, "error_code": "source_withdrawn"}
                        break
                    live = c.execute(
                        "select c.text_hash from app_private.source_chunks c join "
                        "app_private.source_versions s on s.id=c.source_version_id "
                        "where c.id=%s and s.status='ACTIVE'",
                        (pin["chunk_id"],),
                    ).fetchone()
                    if not live or live["text_hash"] != pin["text_hash"]:
                        # Immutable stored result survives withdrawal;
                        # read projection withholds stale content.
                        row = row | {"result_ref": None, "error_code": "source_withdrawn"}
                        break
            return self.dto(row)

    def claim(self, user):
        """Trusted worker entrypoint scoped to an explicit owner, never a learner endpoint."""
        with self.db.transaction(user) as c:
            self.authorize(c)
            self.fences(c)
            # SKIP LOCKED: recovery never waits on a live finalizer/other worker.
            rows = c.execute(
                "select * from app_private.ai_runs where status in "
                "('QUEUED','RUNNING') and model_config ? 'policy' and "
                "(status='QUEUED' or lease_until<=clock_timestamp()) order by "
                "created_at,id limit 1 for update skip locked"
            ).fetchall()
            now = timestamp(c.execute("select clock_timestamp() as now").fetchone()["now"])
            for row in rows:
                if "policy" not in row["model_config"]:
                    continue
                p = graph_policy(row["model_config"]["policy"])
                if p.purpose == "TEST" and not self.allow_test:
                    continue
                if row["status"] == "RUNNING" and timestamp(row["lease_until"]) > now:
                    continue
                if timestamp(row["deadline_at"]) <= now or row["attempt_count"] >= p.max_claims:
                    c.execute(
                        "update app_private.ai_runs set "
                        "status='FAILED',finished_at=clock_timestamp(),error_code='jo"
                        "b_expired_or_attempt_limit' where id=%s",
                        (row["id"],),
                    )
                    self.audit(
                        c, user, row["id"], "ai.expire", {"reason": "deadline_or_claim_limit"}
                    )
                    continue
                if row["status"] == "RUNNING":
                    c.execute(
                        "update app_private.ai_runs set "
                        "status='QUEUED',lease_token=null,lease_until=null where id=%s",
                        (row["id"],),
                    )
                try:
                    self.validate_pinned(c, user, row)
                except (ContextError, AIError) as error:
                    self.reject(c, user, row, self.validation_reason(error))
                    continue
                token = uuid4()
                claimed = c.execute(
                    "update app_private.ai_runs set "
                    "status='RUNNING',attempt_count=attempt_count+1,lease_token=%"
                    "s,lease_until=%s where id=%s returning *",
                    (
                        token,
                        min(
                            now + timedelta(seconds=p.lease_seconds), timestamp(row["deadline_at"])
                        ),
                        row["id"],
                    ),
                ).fetchone()
                self.audit(c, user, row["id"], "ai.claim", {"attempt": claimed["attempt_count"]})
                return claimed
        return None

    def finalize(self, user, claimed, result):
        with self.db.transaction(user) as c:
            self.authorize(c)
            self.fences(c)
            row = c.execute(
                "select * from app_private.ai_runs where id=%s for update", (claimed["id"],)
            ).fetchone()
            self.check_lease(c, row, claimed)
            data = row["request_data"]
            p = graph_policy(row["model_config"]["policy"])
            status, error = result["status"], result.get("error")
            output = None
            pins = []
            try:
                p, current = self.validate_pinned(c, user, row)
                for source in result.get("sources", []):
                    live = c.execute(
                        "select c.text_hash,c.locator,c.embedding_model,s.checksum,s."
                        "status from app_private.source_chunks c join "
                        "app_private.source_versions s on s.id=c.source_version_id "
                        "where c.id=%s and c.source_version_id=%s",
                        (source["chunk_id"], source["source_version_id"]),
                    ).fetchone()
                    if (
                        not live
                        or live["status"] != "ACTIVE"
                        or live["text_hash"] != source["text_hash"]
                        or live["locator"] != source["locator"]
                        or live["checksum"] != source["source_checksum"]
                        or (
                            row.get("provider_execution_pins") is None
                            and live["embedding_model"] != p.embedding_id
                        )
                        or (
                            row.get("provider_execution_pins") is not None
                            and not self.derived_pin(c, row, source)
                        )
                    ):
                        raise ContextError("source_withdrawn")
                    pins.append(
                        (
                            {
                                k: source[k]
                                for k in (
                                    "index_id",
                                    "index_sha256",
                                    "index_space_sha256",
                                    "vector_sha256",
                                    "source_checksum",
                                )
                            }
                            | {"ai_run_id": str(row["id"])}
                            if row.get("provider_execution_pins") is not None
                            else {}
                        )
                        | {
                            k: source[k]
                            for k in ("chunk_id", "source_version_id", "text_hash", "locator")
                        }
                    )
                if status == "SUCCEEDED":
                    value, checks = validate_output(
                        result["output"], row["kind"], current, data["request"], result["sources"]
                    )
                    if row["kind"] == "GENERATE":
                        if c.execute(
                            "select app_private.ai_duplicate(%s) as duplicate", (value["stem"],)
                        ).fetchone()["duplicate"]:
                            raise ContextError("duplicate_question")
                        output = {
                            "type": "QUESTION_CANDIDATE",
                            "ai_run_id": str(row["id"]),
                            "candidate": value,
                            "content_hash": content_hash(value),
                            "sources": pins,
                            "validation": checks,
                        }
                    else:
                        output = {
                            "type": "PLAN_DRAFT",
                            "status": "DRAFT",
                            "ai_run_id": str(row["id"]),
                            "draft": value,
                            "sources": pins,
                            "assessment_id": str(current["assessment_id"]),
                        }
                elif status == "FALLBACK" and pins:
                    output = {
                        "type": "GENERAL_STUDY_RESOURCES",
                        "personalized": False,
                        "source_ids": [x["chunk_id"] for x in pins],
                        "sources": pins,
                    }
                else:
                    status = "FAILED"
            except (ContextError, AIError, ValueError, KeyError) as e:
                status, error, output = (
                    "FAILED",
                    self.validation_reason(e)
                    if isinstance(e, (ContextError, AIError))
                    else "finalization_invalid",
                    None,
                )
            # No raw prompt/context or retrieved text retained in trace/usage/logs.
            safe_log = (
                result.get("validation", [])
                + [{"node": node} for node in result.get("trace", [])]
                + [{"generation_attempts": result.get("attempts", 0)}]
            )
            c.execute("savepoint ai_candidate_result")
            c.execute(
                "update app_private.ai_runs set "
                "status=%s,result_ref=%s,usage_data=%s,validation_log=%s,erro"
                "r_code=%s,finished_at=clock_timestamp() where id=%s",
                (
                    status,
                    Jsonb(output) if output else None,
                    Jsonb(
                        result.get("usage", {})
                        | {
                            "prior_claim_usage_unknown": row["attempt_count"] > 1,
                            "claim_count": row["attempt_count"],
                            "actual_cost_known": False,
                        }
                    ),
                    Jsonb(safe_log),
                    error,
                    row["id"],
                ),
            )
            if status == "SUCCEEDED" and row["kind"] == "GENERATE":
                persisted = c.execute(
                    "select app_private.persist_ai_candidate(%s) as id", (row["id"],)
                ).fetchone()["id"]
                if persisted is None:
                    # Only the sink's explicit exact-duplicate outcome is recoverable.
                    # DB/invariant/audit/lease errors still roll back the entire transaction.
                    c.execute("rollback to savepoint ai_candidate_result")
                    self.check_lease(c, row, claimed)
                    status, error = "FAILED", "duplicate_question"
                    c.execute(
                        "update app_private.ai_runs set status='FAILED',result_ref=null,"
                        "usage_data=%s,validation_log=%s,error_code=%s,"
                        "finished_at=clock_timestamp() "
                        "where id=%s",
                        (
                            Jsonb(
                                result.get("usage", {})
                                | {
                                    "prior_claim_usage_unknown": row["attempt_count"] > 1,
                                    "claim_count": row["attempt_count"],
                                    "actual_cost_known": False,
                                }
                            ),
                            Jsonb(safe_log),
                            error,
                            row["id"],
                        ),
                    )
            c.execute("release savepoint ai_candidate_result")
            self.audit(
                c,
                user,
                row["id"],
                "ai.finalize",
                {"status": status, "reason": error, "source_count": len(pins)},
            )
            return self.dto(
                c.execute("select * from app_private.ai_runs where id=%s", (row["id"],)).fetchone()
            )

    @staticmethod
    def derived_pin(c, row, pin):
        return c.execute(
            "select app_private.rag_pin_valid(%s,%s) as valid", (row["id"], Jsonb(pin))
        ).fetchone()["valid"]

    def work_once(self, user):
        claimed = self.claim(user)
        if claimed is None:
            return None
        rejected = self.preflight(user, claimed)
        if rejected is not None:
            return rejected
        p = graph_policy(claimed["model_config"]["policy"])
        # Claim transaction has committed before retrieval/provider/graph execution begins.
        from datetime import UTC, datetime

        seconds = (
            min(timestamp(claimed["deadline_at"]), timestamp(claimed["lease_until"]))
            - datetime.now(UTC)
        ).total_seconds()
        try:
            provider = (
                self.resolver.for_job(claimed, actor=user)
                if self.resolver is not None
                else self.provider
            )
            retrieval = self.retrieval
            if claimed.get("provider_execution_pins") is not None:
                from app.rag.indexes.runtime import DerivedRetrieval

                retrieval = DerivedRetrieval(self, claimed, provider)
            result = AgentGraph(provider, retrieval, p).run(
                user,
                claimed["request_data"]["context"],
                claimed["request_data"]["request"],
                seconds,
            )
        except (
            ProviderError,
            RAGError,
            ControlError,
            DatabaseUnavailable,
            ValueError,
            TypeError,
            KeyError,
        ):
            result = {
                "status": "FAILED",
                "error": "agent_execution_failed",
                "sources": [],
                "output": None,
                "trace": ["execution_failed"],
                "validation": [],
                "usage": {},
            }
        return self.finalize(user, claimed, result)

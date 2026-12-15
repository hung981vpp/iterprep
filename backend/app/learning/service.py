"""Owner-scoped learning lifecycle; practice never writes assessment measurement state."""

from psycopg.types.json import Jsonb

from app.agents.contracts import JobDTO, JobRequest, ScopedJobRequest
from app.agents.service import AIError, AIService
from app.agents.validation import validate_output
from app.assessment.comparison import compare
from app.assessment.repository import AssessmentError, AssessmentRepository, digest
from app.assessment.service import json_values
from app.learning.context import ContextError, build_context
from app.learning.contracts import LearningPolicy, validate_source_pins
from app.learning.review import milestone_pin, stale_reason


class LearningError(Exception):
    def __init__(self, code, status=409):
        self.code, self.status = code, status
        super().__init__(code)


class LearningService:
    def __init__(self, database, ai_service=None, *, allow_test=False):
        self.db = database
        self.ai = ai_service or AIService(database, None, allow_test=allow_test)
        self.allow_test = allow_test

    @staticmethod
    def authorize(c):
        if not c.execute("select app_private.has_app_role('learner') as ok").fetchone()["ok"]:
            raise LearningError("forbidden", 403)

    def command(self, user, key, operation, payload, run):
        try:
            with self.db.transaction(user) as c:
                self.authorize(c)
                AIService.fences(c)
                AssessmentRepository.lock_owner(c, user)
                hashed = digest(payload)
                old = c.execute(
                    "select request_hash,response_meta from app_private.request_receipts "
                    "where user_id=%s and operation=%s and idempotency_key=%s",
                    (user, operation, key),
                ).fetchone()
                if old:
                    if old["request_hash"] != hashed:
                        raise LearningError("idempotency_conflict")
                    result = old["response_meta"]
                else:
                    result = json_values(run(c))
                    c.execute(
                        "insert into app_private.request_receipts(user_id,operation,"
                        "idempotency_key,request_hash,resource_id,response_meta) "
                        "values(%s,%s,%s,%s,%s,%s)",
                        (user, operation, key, hashed, result["id"], Jsonb(result)),
                    )
                    self.audit(c, user, operation, result, hashed)

            if result.get("_error"):
                raise LearningError(result["_error"])
            return result
        except (ContextError, AIError, AssessmentError) as error:
            raise LearningError(
                error.code if hasattr(error, "code") else str(error), getattr(error, "status", 409)
            ) from None

    @staticmethod
    def audit(c, user, operation, result, hashed):
        c.execute(
            "insert into app_private.audit_events(actor_user_id,action,entity_type,"
            "entity_id,details,outcome) "
            "values(%s,%s,'learning',%s,%s,'SUCCESS')",
            (
                user,
                operation,
                result["id"],
                Jsonb({"status": result.get("status"), "request_hash": hashed}),
            ),
        )

    @staticmethod
    def goal(c, identifier):
        row = c.execute(
            "select * from app_private.learner_goals where id=%s", (identifier,)
        ).fetchone()
        if not row:
            raise LearningError("goal_not_found", 404)
        if not row["is_current"]:
            raise LearningError("goal_not_current")
        return row

    @staticmethod
    def plan(c, identifier, lock=False):
        row = c.execute(
            "select * from app_private.learning_plans where id=%s"
            + (" for update" if lock else ""),
            (identifier,),
        ).fetchone()
        if not row:
            raise LearningError("plan_not_found", 404)
        return row

    @staticmethod
    def tasks(c, identifier):
        return c.execute(
            "select * from app_private.learning_tasks where plan_id=%s order by position",
            (identifier,),
        ).fetchall()

    @staticmethod
    def task_definition(row):
        return {
            k: str(row[k]) if k == "skill_id" else row[k]
            for k in ("skill_id", "task_type", "title", "reason", "criteria", "source_refs")
        }

    def learning_policy(self, c):
        cfg, _ = self.ai.policy(c, historical=True)
        try:
            policy = LearningPolicy.model_validate(cfg["settings"]["learning_service"])
        except (ValueError, KeyError, TypeError):
            raise LearningError("learning_policy_missing_or_invalid") from None
        if policy.purpose == "TEST" and not self.allow_test:
            raise LearningError("learning_policy_missing_or_invalid")
        return cfg, policy

    def validate_plan(self, c, user, plan, *, draft=False):
        self.goal(c, plan["goal_id"])
        snapshot = plan["policy_snapshot"]
        if not snapshot.get("learning") or digest(
            {k: v for k, v in snapshot.items() if k != "hash"}
        ) != snapshot.get("hash"):
            raise LearningError("plan_snapshot_invalid")
        run = c.execute(
            "select * from app_private.ai_runs where id=%s", (plan["ai_run_id"],)
        ).fetchone()
        if not run or run["status"] != "SUCCEEDED" or run["kind"] not in ("PLAN", "ADJUST"):
            raise LearningError("plan_ai_provenance_invalid")
        cfg, policy = self.learning_policy(c)
        if (
            str(cfg["id"]) != snapshot["config_id"]
            or cfg["version"] != snapshot["config_version"]
            or policy.model_dump(mode="json") != snapshot["learning"]
            or run["request_data"]["context_hash"] != snapshot["context_hash"]
        ):
            raise LearningError("plan_policy_changed")
        if draft:
            self.ai.validate_pinned(c, user, run, historical=True)
        else:
            # Progress changes after confirmation; other context fields remain pinned.
            live = build_context(c, user, plan["goal_id"], plan["based_on_assessment_id"])
            old = run["request_data"]["context"]
            ignored = {"learning_progress", "adjustment", "practice_task", "recovery"}
            if {k: v for k, v in live.items() if k not in ignored} != {
                k: v for k, v in old.items() if k not in ignored
            }:
                raise LearningError("plan_evidence_changed")
        task_rows = self.tasks(c, plan["id"])
        if any(
            t["task_type"] == "REASSESS"
            and t["status"] == "COMPLETED"
            and not t["reassessment_evidence"]
            for t in task_rows
        ):
            raise LearningError("learning_milestone_evidence_unbound")
        definitions = [self.task_definition(t) for t in task_rows]
        if digest({"summary": plan["summary"], "tasks": definitions}) != snapshot["content_hash"]:
            raise LearningError("plan_content_changed")
        validate_source_pins(c, snapshot["sources"])
        return policy

    def project_plan(self, c, user, plan):
        usable = False
        reason = None
        if plan["status"] in ("ACTIVE", "DRAFT"):
            try:
                self.validate_plan(c, user, plan, draft=plan["status"] == "DRAFT")
                usable = True
            except (LearningError, ContextError, AIError, AssessmentError) as error:
                reason = getattr(error, "code", str(error))
        else:
            reason = "historical_plan"
        tasks = []
        for t in self.tasks(c, plan["id"]):
            progress = self.progress(c, t)
            tasks.append(
                {
                    "id": str(t["id"]),
                    "skill_id": str(t["skill_id"]),
                    "position": t["position"],
                    "task_type": t["task_type"],
                    "title": t["title"],
                    "reason": t["reason"],
                    "status": t["status"],
                    "content": t["criteria"].get("content", ""),
                    "completion_criteria": t["criteria"].get("description", ""),
                    "practice_criteria": t["criteria"].get("practice"),
                    "sources": t["source_refs"],
                    "carried_from_id": str(t["carried_from_id"]) if t["carried_from_id"] else None,
                    "progress": progress,
                    "reassessment_id": t["reassessment_evidence"].get("assessment_id"),
                }
            )
        return {
            "id": str(plan["id"]),
            "goal_id": str(plan["goal_id"]),
            "version": plan["version"],
            "status": plan["status"],
            "parent_plan_id": str(plan["parent_plan_id"]) if plan["parent_plan_id"] else None,
            "assessment_id": str(plan["based_on_assessment_id"]),
            "ai_run_id": str(plan["ai_run_id"]) if plan["ai_run_id"] else None,
            "summary": plan["summary"],
            "usable": usable,
            "unavailable_reason": reason,
            "tasks": tasks,
        }

    def materialize(self, user, run_id, key):
        def work(c):
            existing = c.execute(
                "select * from app_private.learning_plans where ai_run_id=%s", (run_id,)
            ).fetchone()
            if existing:
                return self.project_plan(c, user, existing)
            run = c.execute("select * from app_private.ai_runs where id=%s", (run_id,)).fetchone()
            if not run:
                raise LearningError("ai_run_not_found", 404)
            self.goal(c, run["goal_id"])
            if (
                run["status"] != "SUCCEEDED"
                or run["kind"] not in ("PLAN", "ADJUST")
                or run["result_ref"].get("type") != "PLAN_DRAFT"
            ):
                raise LearningError("personalized_draft_unavailable")
            _, context = self.ai.validate_pinned(c, user, run, historical=True)
            cfg, policy = self.learning_policy(c)
            pins = run["result_ref"]["sources"]
            validate_source_pins(c, pins)
            sources = []
            for pin in pins:
                for skill in c.execute(
                    "select skill_id from app_private.source_skills where source_version_id=%s",
                    (pin["source_version_id"],),
                ).fetchall():
                    sources.append(pin | {"skill_id": str(skill["skill_id"])})
            value, _ = validate_output(
                run["result_ref"]["draft"],
                run["kind"],
                context,
                run["request_data"]["request"],
                sources,
            )
            active = c.execute(
                "select * from app_private.learning_plans where goal_id=%s and status='ACTIVE'",
                (run["goal_id"],),
            ).fetchone()
            recovery = context.get("recovery")
            parent = context.get("adjustment", {}).get("parent_plan_id") or (recovery or {}).get(
                "replaces_plan_id"
            )
            if (active is not None and str(active["id"]) != parent) or (
                parent is not None and active is None
            ):
                raise LearningError("plan_adjustment_required")
            refs = {p["chunk_id"]: p for p in pins}
            definitions = []
            for t in value["tasks"]:
                criteria = {
                    "version": "learning-v1",
                    "content": t["content"],
                    "description": t["completion_criteria"],
                }
                if t["task_type"] == "PRACTICE":
                    criteria["practice"] = {
                        "min_answers": policy.practice_min_answers,
                        "min_accuracy": policy.practice_min_accuracy,
                        "require_unassisted": policy.require_unassisted,
                    }
                definitions.append(
                    {
                        "skill_id": t["skill_id"],
                        "task_type": t["task_type"],
                        "title": t["title"],
                        "reason": t["reason"],
                        "criteria": criteria,
                        "source_refs": [refs[i] for i in t["source_ids"]],
                    }
                )
            definitions.append(
                {
                    "skill_id": context["skill_order"][-1],
                    "task_type": "REASSESS",
                    "title": "Reassess using independent questions",
                    "reason": "Practice completion does not establish measured ability.",
                    "criteria": {
                        "version": "learning-v1",
                        "content": "Complete a new independent reassessment.",
                        "description": "Server verifies published compatible reassessment "
                        "evidence.",
                        "baseline_id": str(run["request_data"]["request"]["assessment_id"]),
                    },
                    "source_refs": [],
                }
            )
            snap = {
                "learning": policy.model_dump(mode="json"),
                "config_id": str(cfg["id"]),
                "config_version": cfg["version"],
                "context_hash": run["request_data"]["context_hash"],
                "sources": pins,
                "content_hash": digest({"summary": value["summary"], "tasks": definitions}),
            }
            if recovery:
                snap["recovery"] = recovery
            snap["hash"] = digest(snap)
            version = c.execute(
                "select coalesce(max(version),0)+1 as n from app_private.learning_plans "
                "where goal_id=%s",
                (run["goal_id"],),
            ).fetchone()["n"]
            plan = c.execute(
                "insert into app_private.learning_plans(goal_id,based_on_assessment_id,"
                "version,parent_plan_id,ai_run_id,summary,policy_snapshot) "
                "values(%s,%s,%s,%s,%s,%s,%s) returning *",
                (
                    run["goal_id"],
                    run["request_data"]["request"]["assessment_id"],
                    version,
                    parent,
                    run_id,
                    value["summary"],
                    Jsonb(snap),
                ),
            ).fetchone()
            previous = self.tasks(c, parent) if parent and not recovery else []
            used = set()
            for i, t in enumerate(definitions, 1):
                carry = next(
                    (
                        old
                        for old in previous
                        if str(old["id"]) not in used
                        and self.task_definition(old) == t
                        and old["status"] == "COMPLETED"
                    ),
                    None,
                )
                if carry:
                    used.add(str(carry["id"]))
                c.execute(
                    "insert into app_private.learning_tasks(plan_id,skill_id,position,"
                    "task_type,title,reason,criteria,source_refs,status,completed_at,"
                    "carried_from_id) "
                    "values(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                    (
                        plan["id"],
                        t["skill_id"],
                        i,
                        t["task_type"],
                        t["title"],
                        t["reason"],
                        Jsonb(t["criteria"]),
                        Jsonb(t["source_refs"]),
                        "COMPLETED" if carry else "PENDING",
                        carry["completed_at"] if carry else None,
                        carry["id"] if carry else None,
                    ),
                )
            return self.project_plan(c, user, plan)

        return self.command(user, key, "learning.materialize", {"ai_run_id": str(run_id)}, work)

    def transition(self, user, identifier, action, key):
        def work(c):
            plan = self.plan(c, identifier, True)
            if action in ("confirm", "reject"):
                if plan["status"] != "DRAFT":
                    raise LearningError("plan_not_draft")
                if action == "confirm":
                    self.validate_plan(c, user, plan, draft=True)
                    active = c.execute(
                        "select * from app_private.learning_plans where goal_id=%s and "
                        "status='ACTIVE' for update",
                        (plan["goal_id"],),
                    ).fetchone()
                    if (active is not None and active["id"] != plan["parent_plan_id"]) or (
                        active is None and plan["parent_plan_id"] is not None
                    ):
                        raise LearningError("plan_parent_changed")
                    if active:
                        # Void outstanding practice while its old plan is still ACTIVE.
                        c.execute(
                            "update app_private.practice_items set state='VOID',"
                            "void_reason='PLAN_SUPERSEDED' "
                            "where state='ISSUED' and task_id in (select id from "
                            "app_private.learning_tasks where plan_id=%s)",
                            (active["id"],),
                        )
                        c.execute(
                            "update app_private.learning_plans set status='SUPERSEDED' where id=%s",
                            (active["id"],),
                        )
                    c.execute(
                        "update app_private.learning_plans set status='ACTIVE',"
                        "confirmed_at=clock_timestamp() where id=%s",
                        (identifier,),
                    )
                else:
                    c.execute(
                        "update app_private.learning_plans set status='REJECTED' where id=%s",
                        (identifier,),
                    )
            elif action == "complete":
                if plan["status"] != "ACTIVE":
                    raise LearningError("plan_not_active")
                self.validate_plan(c, user, plan)
                if any(t["status"] != "COMPLETED" for t in self.tasks(c, identifier)):
                    raise LearningError("plan_tasks_incomplete")
                c.execute(
                    "update app_private.learning_plans set status='COMPLETED' where id=%s",
                    (identifier,),
                )
            else:
                raise LearningError("unknown_plan_transition", 422)
            return self.project_plan(c, user, self.plan(c, identifier))

        return self.command(user, key, "learning." + action, {"id": str(identifier)}, work)

    def task(self, c, user, identifier, *, allow_completed=False):
        row = c.execute(
            "select * from app_private.learning_tasks where id=%s", (identifier,)
        ).fetchone()
        if not row:
            raise LearningError("task_not_found", 404)
        plan = self.plan(c, row["plan_id"], True)
        if plan["status"] != "ACTIVE":
            raise LearningError("plan_not_active")
        self.validate_plan(c, user, plan)
        if row["status"] == "COMPLETED" and not allow_completed:
            raise LearningError("task_already_completed")
        if any(
            t["position"] < row["position"] and t["status"] != "COMPLETED"
            for t in self.tasks(c, plan["id"])
        ):
            raise LearningError("task_prerequisite_incomplete")
        return row, plan

    @staticmethod
    def progress(c, task):
        seen = set()
        while task.get("carried_from_id"):
            if str(task["id"]) in seen or len(seen) > 30:
                raise LearningError("carried_progress_chain_invalid")
            seen.add(str(task["id"]))
            previous = c.execute(
                "select * from app_private.learning_tasks where id=%s", (task["carried_from_id"],)
            ).fetchone()
            if (
                not previous
                or previous["skill_id"] != task["skill_id"]
                or previous["task_type"] != task["task_type"]
                or previous["criteria"] != task["criteria"]
                or previous["source_refs"] != task["source_refs"]
            ):
                raise LearningError("carried_progress_chain_invalid")
            task = previous
        rows = c.execute(
            "select is_correct,hint_count from app_private.practice_items where task_id=%s "
            "and state='ANSWERED'",
            (task["id"],),
        ).fetchall()
        rule = task["criteria"].get("practice", {})
        eligible = [r for r in rows if not rule.get("require_unassisted") or r["hint_count"] == 0]
        correct = sum(bool(r["is_correct"]) for r in eligible)
        return {
            "answered": len(rows),
            "qualifying_answers": len(eligible),
            "correct": correct,
            "accuracy": correct / len(eligible) if eligible else None,
        }

    def complete_task(self, user, identifier, key, assessment_id=None):
        def work(c):
            task, plan = self.task(c, user, identifier)
            if assessment_id is not None and task["task_type"] != "REASSESS":
                raise LearningError("assessment_id_requires_reassessment_task", 422)
            pin = {}
            if task["task_type"] == "PRACTICE":
                stats = self.progress(c, task)
                rule = task["criteria"]["practice"]
                if (
                    stats["qualifying_answers"] < rule["min_answers"]
                    or stats["accuracy"] is None
                    or stats["accuracy"] < rule["min_accuracy"]
                ):
                    raise LearningError("practice_criteria_not_met")
            elif task["task_type"] == "REASSESS":
                candidates = c.execute(
                    "select id from app_private.assessments where goal_id=%s and baseline_id=%s "
                    "and mode='REASSESS' and status='COMPLETED' and (%s::uuid is null or id=%s) "
                    "order by created_at desc,id desc",
                    (plan["goal_id"], plan["based_on_assessment_id"], assessment_id, assessment_id),
                ).fetchall()
                if not candidates:
                    raise LearningError("reassessment_required")
                for candidate in candidates:
                    value = c.execute(
                        "select app_private.learning_reassessment_pin(%s,%s) as pin",
                        (plan["id"], candidate["id"]),
                    ).fetchone()["pin"]
                    if value:
                        compare(c, candidate["id"])
                        pin = value
                        break
                if not pin:
                    raise LearningError("learning_reassessment_temporal_ineligible")
            c.execute(
                "update app_private.learning_tasks set status='COMPLETED',"
                "completed_at=clock_timestamp(),reassessment_evidence=%s where id=%s",
                (Jsonb(pin), identifier),
            )
            return self.project_plan(c, user, self.plan(c, plan["id"]))

        payload = {"id": str(identifier)}
        if assessment_id is not None:
            payload["assessment_id"] = str(assessment_id)
        return self.command(user, key, "learning.complete_task", payload, work)

    def get(self, user, identifier):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            return self.project_plan(c, user, self.plan(c, identifier))

    def history(self, user, goal_id, limit=20, cursor=None):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            if not c.execute(
                "select 1 from app_private.learner_goals where id=%s", (goal_id,)
            ).fetchone():
                raise LearningError("goal_not_found", 404)
            rows = c.execute(
                "select id,version,status,parent_plan_id,based_on_assessment_id,created_at "
                "from app_private.learning_plans "
                "where goal_id=%s and (%s::uuid is null or id<%s) order by id desc limit %s",
                (goal_id, cursor, cursor, limit),
            ).fetchall()
            return json_values(rows)

    def active(self, user, goal_id):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            self.goal(c, goal_id)
            row = c.execute(
                "select * from app_private.learning_plans where goal_id=%s and status='ACTIVE'",
                (goal_id,),
            ).fetchone()
            return self.project_plan(c, user, row) if row else None

    @staticmethod
    def replay_job(c, key, expected):
        receipt = c.execute(
            "select request_hash,resource_id,response_meta from "
            "app_private.request_receipts where operation='ai.create' and "
            "idempotency_key=%s",
            (key,),
        ).fetchone()
        if not receipt:
            return None
        run = c.execute(
            "select request_data from app_private.ai_runs where id=%s", (receipt["resource_id"],)
        ).fetchone()
        if not run or digest(run["request_data"]["request"]) != receipt["request_hash"]:
            raise LearningError("job_receipt_invalid")
        raw = run["request_data"]["request"]
        if any(raw.get(k) != v for k, v in expected.items()):
            raise LearningError("idempotency_conflict")
        return JobDTO.model_validate(receipt["response_meta"])

    def request_generation(self, user, task_id, difficulty, key):
        with self.db.transaction(user) as c:
            self.authorize(c)
            AIService.fences(c)
            AssessmentRepository.lock_owner(c, user)
            replay = self.replay_job(
                c,
                key,
                {"kind": "GENERATE", "task_id": str(task_id), "practice_difficulty": difficulty},
            )
            if replay is not None:
                return replay
            task, plan = self.task(c, user, task_id)
            if task["task_type"] != "PRACTICE":
                raise LearningError("practice_task_required")
            request = ScopedJobRequest(
                goal_id=str(plan["goal_id"]),
                assessment_id=str(plan["based_on_assessment_id"]),
                kind="GENERATE",
                task_id=str(task_id),
                skill_id=str(task["skill_id"]),
                objective=task["criteria"]["description"][:1000],
                practice_difficulty=difficulty,
            )
        return self.ai.create(user, request, key)

    def request_adjustment(self, user, plan_id, assessment_id, key):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            replay = self.replay_job(
                c,
                key,
                {
                    "kind": "ADJUST",
                    "parent_plan_id": str(plan_id),
                    "assessment_id": str(assessment_id),
                },
            )
            if replay is not None:
                return replay
            plan = self.plan(c, plan_id)
            if plan["status"] != "ACTIVE":
                raise LearningError("plan_not_active")
            self.validate_plan(c, user, plan)
            milestone_pin(c, plan_id, assessment_id, completed=True)
            result = compare(c, assessment_id)
            if result["baseline_id"] != str(plan["based_on_assessment_id"]):
                raise LearningError("adjustment_baseline_mismatch")
            request = ScopedJobRequest(
                goal_id=str(plan["goal_id"]),
                assessment_id=str(assessment_id),
                kind="ADJUST",
                parent_plan_id=str(plan_id),
                objective=(
                    "Adjust the current plan using the verified reassessment comparison "
                    "and actual progress."
                ),
                practice_difficulty="STANDARD",
            )
        return self.ai.create(user, request, key)

    def request_plan(self, user, goal_id, assessment_id, key):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            replay = self.replay_job(
                c,
                key,
                {
                    "kind": "PLAN",
                    "goal_id": str(goal_id),
                    "assessment_id": str(assessment_id),
                    "replaces_plan_id": None,
                },
            )
            if replay is not None:
                return replay
            self.goal(c, goal_id)
            if c.execute(
                "select 1 from app_private.learning_plans where goal_id=%s and status='ACTIVE'",
                (goal_id,),
            ).fetchone():
                raise LearningError("plan_adjustment_required")
        return self.ai.create(
            user,
            JobRequest(
                goal_id=str(goal_id),
                assessment_id=str(assessment_id),
                kind="PLAN",
                objective=(
                    "Propose a sourced learning plan from the verified gaps and prerequisites."
                ),
                practice_difficulty="STANDARD",
            ),
            key,
        )

    def recovery_readiness(self, user, plan_id):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            plan = self.plan(c, plan_id)
            self.goal(c, plan["goal_id"])
            if plan["status"] != "ACTIVE":
                raise LearningError("plan_not_active")
            reason = stale_reason(c, user, plan)
            if reason is None:
                return {"ready": False, "code": "plan_recovery_not_required"}
            try:
                self.learning_policy(c)
            except (LearningError, AIError) as error:
                return {"ready": False, "code": error.code, "reason": reason}
            rows = c.execute(
                "select id from app_private.assessments where goal_id=%s and "
                "status='COMPLETED' order by created_at desc,id desc",
                (plan["goal_id"],),
            ).fetchall()
            for row in rows:
                if c.execute(
                    "select app_private.ai_assessment_usable(%s) as ok", (row["id"],)
                ).fetchone()["ok"]:
                    context = build_context(c, user, plan["goal_id"], row["id"])
                    _, policy = self.ai.policy(c)
                    has_source = c.execute(
                        "select 1 from app_private.source_versions s "
                        "join app_private.source_chunks c "
                        "on c.source_version_id=s.id join app_private.source_skills sk "
                        "on sk.source_version_id=s.id where s.status='ACTIVE' "
                        "and sk.skill_id=any(%s::uuid[]) and %s=any(s.technologies) "
                        "and c.embedding_model=%s and "
                        "s.processing_meta->'scope'->'framework_ids' ? %s "
                        "and s.processing_meta->'scope'->'levels' ? %s limit 1",
                        (
                            list(context["skills"]),
                            context["technology"],
                            policy.embedding_id,
                            context["framework_id"],
                            context["level"],
                        ),
                    ).fetchone()
                    if not has_source:
                        return {
                            "ready": False,
                            "code": "current_knowledge_sources_required",
                            "reason": reason,
                        }
                    return {
                        "ready": True,
                        "code": "replacement_ready",
                        "reason": reason,
                        "assessment_id": str(row["id"]),
                        "carry_progress": False,
                    }
            return {"ready": False, "code": "new_assessment_required", "reason": reason}

    def request_replacement(self, user, plan_id, assessment_id, key):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            replay = self.replay_job(
                c,
                key,
                {
                    "kind": "PLAN",
                    "replaces_plan_id": str(plan_id),
                    "assessment_id": str(assessment_id),
                },
            )
            if replay is not None:
                return replay
            plan = self.plan(c, plan_id)
            self.goal(c, plan["goal_id"])
            if plan["status"] != "ACTIVE":
                raise LearningError("plan_not_active")
            if stale_reason(c, user, plan) is None:
                raise LearningError("plan_recovery_not_required")
            self.learning_policy(c)
            request = ScopedJobRequest(
                goal_id=str(plan["goal_id"]),
                assessment_id=str(assessment_id),
                kind="PLAN",
                replaces_plan_id=str(plan_id),
                objective=(
                    "Propose a replacement from current eligible evidence and active sources; "
                    "do not carry stale progress."
                ),
                practice_difficulty="STANDARD",
            )
        return self.ai.create(user, request, key)

    def readiness(self, user, goal_id):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            self.goal(c, goal_id)
            row = c.execute(
                "select id from app_private.assessments where goal_id=%s and "
                "status='COMPLETED' order by created_at desc,id desc limit 1",
                (goal_id,),
            ).fetchone()
            if not row:
                return {"ready": False, "code": "assessment_required"}
            try:
                build_context(c, user, goal_id, row["id"])
                self.learning_policy(c)
            except (ContextError, LearningError, AIError) as error:
                return {"ready": False, "code": getattr(error, "code", str(error))}
            return {"ready": True, "code": "ready", "assessment_id": str(row["id"])}

    def skill_summary(self, user, goal_id):
        with self.db.transaction(user, read_only=True) as c:
            self.authorize(c)
            self.goal(c, goal_id)
            row = c.execute(
                "select id from app_private.assessments where goal_id=%s and "
                "status='COMPLETED' order by created_at desc,id desc limit 1",
                (goal_id,),
            ).fetchone()
            if (
                not row
                or not c.execute(
                    "select app_private.ai_assessment_usable(%s) as ok", (row["id"],)
                ).fetchone()["ok"]
            ):
                return {"available": False, "reason": "measured_evidence_unavailable", "skills": []}
            results = c.execute(
                "select skill_id,theta_hat,posterior_sd,target_theta,evidence_count,status,"
                "scale_key from app_private.skill_results where assessment_id=%s order by "
                "skill_id",
                (row["id"],),
            ).fetchall()
            return {
                "available": True,
                "assessment_id": str(row["id"]),
                "skills": json_values(results),
            }

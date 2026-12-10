"""Practice issuance, feedback and progress are separate from official ability estimates."""

from datetime import timedelta

from psycopg.types.json import Jsonb

from app.assessment.repository import AssessmentRepository, digest, timestamp
from app.learning.context import ContextError
from app.learning.contracts import validate_source_pins
from app.learning.service import LearningError


class PracticeService:
    def __init__(self, learning):
        self.learning = learning
        self.db = learning.db

    @staticmethod
    def item(c, identifier, lock=False):
        row = c.execute(
            "select * from app_private.practice_items where id=%s"
            + (" for update" if lock else ""),
            (identifier,),
        ).fetchone()
        if not row:
            raise LearningError("practice_item_not_found", 404)
        return row

    def pool(self, c, user, task, plan):
        goal = c.execute(
            "select f.level,f.technology from app_private.learner_goals g join "
            "app_private.frameworks f on f.id=g.framework_id where g.id=%s",
            (plan["goal_id"],),
        ).fetchone()
        exposed = AssessmentRepository.exposed(c, user)
        return [
            q
            for q in c.execute(
                "select * from app_private.question_versions where skill_id=%s and "
                "level=%s and %s=any(technologies) order by (origin='AI') desc,id",
                (task["skill_id"], goal["level"], goal["technology"]),
            ).fetchall()
            if str(q["family_key"]) not in exposed
        ]

    def readiness(self, user, task_id):
        try:
            with self.db.transaction(user) as c:
                self.learning.authorize(c)
                task, plan = self.learning.task(c, user, task_id)
                if task["task_type"] != "PRACTICE":
                    raise LearningError("practice_task_required")
                ready = bool(self.pool(c, user, task, plan))
                return {
                    "ready": ready,
                    "code": "ready" if ready else "practice_bank_unavailable_or_pending_review",
                }
        except (LearningError, ContextError) as error:
            if getattr(error, "status", 409) in (403, 404):
                raise
            return {"ready": False, "code": getattr(error, "code", str(error))}

    def issue(self, user, task_id, key):
        def work(c):
            task, plan = self.learning.task(c, user, task_id)
            if task["task_type"] != "PRACTICE":
                raise LearningError("practice_task_required")
            now = AssessmentRepository.now(c)
            issued = c.execute(
                "select * from app_private.practice_items where task_id=%s and "
                "state='ISSUED' for update",
                (task_id,),
            ).fetchone()
            if issued:
                if timestamp(issued["content_snapshot"]["expires_at"]) > now:
                    return self.project(c, issued)
                c.execute(
                    "update app_private.practice_items set state='VOID',"
                    "void_reason='EXPIRED' where id=%s",
                    (issued["id"],),
                )
            pool = self.pool(c, user, task, plan)
            if not pool:
                raise LearningError("practice_bank_unavailable_or_pending_review")
            q = pool[0]
            policy = self.learning.validate_plan(c, user, plan)
            pins = c.execute(
                "select app_private.practice_source_pins(%s) as pins", (q["id"],)
            ).fetchone()["pins"]
            validate_source_pins(c, pins)
            snapshot = {
                "schema_version": 1,
                "question_id": str(q["id"]),
                "content_hash": q["content_hash"],
                "revision": q["revision"],
                "question": {
                    "stem": q["stem"],
                    "code_snippet": q["code_snippet"],
                    "options": q["options"],
                    "skill_id": str(q["skill_id"]),
                },
                "origin": q["origin"],
                "sources": pins,
                "learning_policy": policy.model_dump(mode="json"),
                "expires_at": (now + timedelta(seconds=policy.practice_seconds)).isoformat(),
            }
            snapshot["hash"] = digest(snapshot)
            run = (
                c.execute(
                    "select id from app_private.ai_runs where id=%s and goal_id=%s",
                    (q["ai_run_id"], plan["goal_id"]),
                ).fetchone()
                if q["ai_run_id"]
                else None
            )
            row = c.execute(
                "insert into app_private.practice_items(goal_id,task_id,"
                "question_version_id,ai_run_id,option_order,content_snapshot) "
                "values(%s,%s,%s,%s,%s,%s) returning *",
                (
                    plan["goal_id"],
                    task_id,
                    q["id"],
                    run["id"] if run else None,
                    Jsonb([o["id"] for o in q["options"]]),
                    Jsonb(snapshot),
                ),
            ).fetchone()
            return self.project(c, row)

        return self.learning.command(user, key, "practice.issue", {"task_id": str(task_id)}, work)

    def validate_item(self, c, row):
        snapshot = row["content_snapshot"]
        if digest({k: v for k, v in snapshot.items() if k != "hash"}) != snapshot.get("hash"):
            raise LearningError("practice_snapshot_invalid")
        if AssessmentRepository.now(c) >= timestamp(snapshot["expires_at"]):
            raise LearningError("practice_item_expired")
        q = c.execute(
            "select * from app_private.question_versions where id=%s", (row["question_version_id"],)
        ).fetchone()
        if (
            not q
            or q["content_hash"] != snapshot["content_hash"]
            or q["revision"] != snapshot["revision"]
        ):
            raise LearningError("practice_evidence_withdrawn")
        validate_source_pins(c, snapshot["sources"])
        return q

    @staticmethod
    def project(c, row):
        snapshot = row["content_snapshot"]
        question = snapshot.get("question")
        current = True
        reason = None
        try:
            validate_source_pins(c, snapshot.get("sources", []))
            if not c.execute(
                "select 1 from app_private.question_versions where id=%s and "
                "content_hash=%s and revision=%s",
                (
                    row["question_version_id"],
                    snapshot.get("content_hash"),
                    snapshot.get("revision"),
                ),
            ).fetchone():
                current = False
                reason = "question_no_longer_eligible"
        except ContextError:
            current = False
            reason = "source_withdrawn"
        feedback = None
        if row["state"] == "ANSWERED":
            receipt = c.execute(
                "select response_meta from app_private.request_receipts where "
                "operation='practice.answer' and resource_id=%s order by created_at limit 1",
                (row["id"],),
            ).fetchone()
            if receipt:
                feedback = receipt["response_meta"].get("feedback")
        return {
            "id": str(row["id"]),
            "task_id": str(row["task_id"]),
            "goal_id": str(row["goal_id"]),
            "status": row["state"],
            "mode": "PRACTICE",
            "origin": snapshot.get("origin"),
            "question": question,
            "hint_count": row["hint_count"],
            "expires_at": snapshot.get("expires_at"),
            "feedback": feedback,
            "evidence_current": current,
            "unavailable_reason": reason,
        }

    def answer(self, user, identifier, option, key):
        def work(c):
            row = self.item(c, identifier, True)
            if row["state"] != "ISSUED":
                raise LearningError("practice_item_not_issued")
            task, plan = self.learning.task(c, user, row["task_id"])
            try:
                q = self.validate_item(c, row)
            except (LearningError, ContextError) as error:
                c.execute(
                    "update app_private.practice_items set state='VOID',void_reason=%s where id=%s",
                    (getattr(error, "code", str(error)), identifier),
                )
                return {
                    "id": str(identifier),
                    "status": "VOID",
                    "_error": getattr(error, "code", str(error)),
                }
            if option not in {o["id"] for o in q["options"]}:
                raise LearningError("invalid_option", 422)
            correct = option == q["correct_option"]
            c.execute(
                "update app_private.practice_items set state='ANSWERED',selected_option=%s,"
                "is_correct=%s,answered_at=clock_timestamp() where id=%s",
                (option, correct, identifier),
            )
            c.execute(
                "insert into app_private.question_exposures(user_id,question_version_id,"
                "family_key,kind,context_id) "
                "values(%s,%s,%s,'SOLUTION',%s)",
                (user, q["id"], q["family_key"], identifier),
            )
            stats = self.learning.progress(c, task)
            rule = task["criteria"]["practice"]
            if (
                stats["qualifying_answers"] >= rule["min_answers"]
                and stats["accuracy"] is not None
                and stats["accuracy"] >= rule["min_accuracy"]
            ):
                c.execute(
                    "update app_private.learning_tasks set status='COMPLETED',"
                    "completed_at=clock_timestamp() where id=%s",
                    (task["id"],),
                )
            elif task["status"] == "PENDING":
                c.execute(
                    "update app_private.learning_tasks set status='IN_PROGRESS' where id=%s",
                    (task["id"],),
                )
            result = self.project(c, self.item(c, identifier))
            result["feedback"] = {
                "selected_option": option,
                "is_correct": correct,
                "correct_option": q["correct_option"],
                "explanation": q["explanation"],
                "sources": row["content_snapshot"]["sources"],
                "progress": stats,
                "ability_updated": False,
            }
            return result

        return self.learning.command(
            user, key, "practice.answer", {"id": str(identifier), "option_id": option}, work
        )

    def hint(self, user, identifier, key):
        def work(c):
            row = self.item(c, identifier, True)
            if row["state"] != "ISSUED":
                raise LearningError("practice_item_not_issued")
            self.learning.task(c, user, row["task_id"])
            self.validate_item(c, row)
            limit = row["content_snapshot"]["learning_policy"]["hint_limit"]
            if row["hint_count"] >= limit:
                raise LearningError("practice_hint_limit")
            pins = row["content_snapshot"]["sources"]
            if not pins:
                raise LearningError("grounded_hint_unavailable")
            chunk = c.execute(
                "select text_body from app_private.source_chunks where id=%s",
                (pins[0]["chunk_id"],),
            ).fetchone()
            if not chunk:
                raise LearningError("source_withdrawn")
            c.execute(
                "update app_private.practice_items set hint_count=hint_count+1 where id=%s",
                (identifier,),
            )
            return {
                "id": str(identifier),
                "status": "ISSUED",
                "hint_count": row["hint_count"] + 1,
                "hint": {
                    "type": "SOURCE_EXCERPT",
                    "text": chunk["text_body"][:300],
                    "source": pins[0],
                },
            }

        return self.learning.command(user, key, "practice.hint", {"id": str(identifier)}, work)

    def report(self, user, identifier, reason, key):
        def work(c):
            row = self.item(c, identifier)
            exposure = c.execute(
                "select id from app_private.question_exposures where context_id=%s and "
                "kind='PRACTICE'",
                (identifier,),
            ).fetchone()
            if not exposure:
                raise LearningError("practice_exposure_missing")
            report = c.execute(
                "insert into app_private.question_reports(user_id,exposure_id,reason) "
                "values(%s,%s,%s) returning id,status",
                (user, exposure["id"], reason),
            ).fetchone()
            return {
                "id": str(report["id"]),
                "status": report["status"],
                "practice_item_id": str(row["id"]),
            }

        return self.learning.command(
            user, key, "practice.report", {"id": str(identifier), "reason": reason}, work
        )

    def get(self, user, identifier):
        with self.db.transaction(user, read_only=True) as c:
            self.learning.authorize(c)
            return self.project(c, self.item(c, identifier))

    def history(self, user, goal_id, limit=20, cursor=None):
        with self.db.transaction(user, read_only=True) as c:
            self.learning.authorize(c)
            if not c.execute(
                "select 1 from app_private.learner_goals where id=%s", (goal_id,)
            ).fetchone():
                raise LearningError("goal_not_found", 404)
            rows = c.execute(
                "select id,task_id,state,is_correct,hint_count,issued_at,answered_at from "
                "app_private.practice_items "
                "where goal_id=%s and (%s::uuid is null or id<%s) order by id desc limit %s",
                (goal_id, cursor, cursor, limit),
            ).fetchall()
            from app.assessment.service import json_values

            return json_values(rows)

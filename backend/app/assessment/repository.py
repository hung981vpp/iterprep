"""Assessment SQL under the restricted capability. No HTTP or learner-supplied scoring."""

import hashlib
import json
from datetime import datetime
from uuid import UUID

from psycopg.types.json import Jsonb

from app.assessment.schemas import Session


def canonical_numbers(value):
    # PostgreSQL JSONB canonicalizes 0.0 -> 0. Hash equal JSON numeric values equally.
    if isinstance(value, dict):
        return {key: canonical_numbers(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [canonical_numbers(item) for item in value]
    if type(value) is float and value.is_integer():
        return int(value)
    return value


def digest(value):
    return hashlib.sha256(
        json.dumps(
            canonical_numbers(value),
            sort_keys=True,
            separators=(",", ":"),
            default=str,
            allow_nan=False,
        ).encode()
    ).hexdigest()


def timestamp(value):
    return (
        value
        if isinstance(value, datetime)
        else datetime.fromisoformat(value.replace("Z", "+00:00"))
    )


class AssessmentError(Exception):
    def __init__(self, code, status=409):
        self.code, self.status = code, status
        super().__init__(code)


class AssessmentRepository:
    def __init__(self, database):
        self.database = database

    def transaction(self, user, *, read_only=False):
        if read_only:
            return self.database.transaction(user, read_only=True)
        return self.database.transaction(user)

    @staticmethod
    def authorize(c):
        if not c.execute("select app_private.has_app_role('learner') as allowed").fetchone()[
            "allowed"
        ]:
            raise AssessmentError("forbidden", 403)

    @staticmethod
    def lock_owner(c, user):
        # Consistent owner -> exposure -> receipt -> session -> issued item -> states order.
        c.execute("select pg_advisory_xact_lock(hashtextextended(%s,0))", ("goal:" + str(user),))
        c.execute(
            "select pg_advisory_xact_lock(hashtextextended(%s,0))", ("exposure:" + str(user),)
        )

    @staticmethod
    def lock_evidence(c):
        # Shared with every statement that can withdraw a question/parameter. Held to commit.
        c.execute("select pg_advisory_xact_lock_shared(247,5)")

    @staticmethod
    def now(c):
        return timestamp(c.execute("select clock_timestamp() as value").fetchone()["value"])

    @staticmethod
    def receipt(c, user, operation, key, request_hash):
        row = c.execute(
            """select request_hash,response_meta from app_private.request_receipts
            where user_id=%s and operation=%s and idempotency_key=%s""",
            (user, operation, key),
        ).fetchone()
        if row and row["request_hash"] != request_hash:
            raise AssessmentError("idempotency_conflict")
        return row["response_meta"] if row else None

    @staticmethod
    def record(c, user, operation, key, request_hash, resource, result, *, entity="assessments"):
        c.execute(
            """insert into app_private.request_receipts
            (user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
            values(%s,%s,%s,%s,%s,%s)""",
            (user, operation, key, request_hash, resource, Jsonb(result)),
        )
        details = {"status": result["status"], "request_hash": request_hash}
        if operation == "assessment.answer" and result.get("accepted_item_id"):
            outcomes = []
            for row in c.execute(
                """select skill_id,diagnosis_state from app_private.assessment_skill_states
                where assessment_id=%s""",
                (resource,),
            ).fetchall():
                diagnostic = row["diagnosis_state"].get("knowledge_diagnosis")
                if diagnostic and diagnostic["last_item_id"] == result["accepted_item_id"]:
                    outcomes.extend(
                        {
                            "skill_id": str(row["skill_id"]),
                            "scope_id": o["scope_id"],
                            "reason": o["reason"],
                            "updated_hypothesis_count": len(o["updated_hypotheses"]),
                        }
                        for o in diagnostic["last_outcomes"]
                    )
            details["diagnosis_outcomes"] = outcomes or [{"reason": "NOT_CONFIGURED"}]
        c.execute(
            """insert into app_private.audit_events(actor_user_id,action,entity_type,
            entity_id,outcome,details) values(%s,%s,%s,%s,'SUCCESS',%s)""",
            (
                user,
                operation,
                entity,
                resource,
                Jsonb(details),
            ),
        )

    @staticmethod
    def goal(c, goal_id):
        row = c.execute(
            """select g.id,g.is_current,g.framework_id,f.status as framework_status,
            f.version as framework_version,f.level,f.technology,t.is_active as technology_active,
            r.is_active as role_active from app_private.learner_goals g
            join app_private.frameworks f on f.id=g.framework_id
            join app_private.technologies t on t.code=f.technology
            join app_private.career_roles r on r.id=f.career_role_id where g.id=%s""",
            (goal_id,),
        ).fetchone()
        if not row:
            raise AssessmentError("goal_not_found", 404)
        skills = c.execute(
            """select fs.skill_id,fs.target_theta,fs.weight,fs.is_required,s.code,s.is_active
            from app_private.framework_skills fs join app_private.skills s on s.id=fs.skill_id
            where fs.framework_id=%s order by fs.skill_id""",
            (row["framework_id"],),
        ).fetchall()
        return row, skills

    @staticmethod
    def config(c):
        return c.execute("""select * from app_private.assessment_configs where status='PUBLISHED'
            order by version desc limit 1""").fetchone()

    @staticmethod
    def config_by_id(c, identifier):
        return c.execute(
            "select * from app_private.assessment_configs where id=%s", (identifier,)
        ).fetchone()

    @staticmethod
    def diagnosis_catalog(c, identifiers):
        if not identifiers:
            return []
        return c.execute(
            """select id,skill_id,family_key,options,content_hash from app_private.question_versions
            where id=any(%s::uuid[])""",
            ([UUID(value) for value in identifiers],),
        ).fetchall()

    @staticmethod
    def diagnosis_goal_framework(c, goal_id):
        return c.execute(
            """select f.id,f.version from app_private.learner_goals g
            join app_private.frameworks f on f.id=g.framework_id where g.id=%s""",
            (goal_id,),
        ).fetchone()

    @staticmethod
    def diagnosis_frameworks(c, identifiers):
        if not identifiers:
            return []
        return c.execute(
            """select f.id,f.version,fs.skill_id from app_private.frameworks f
            join app_private.framework_skills fs on fs.framework_id=f.id
            where f.id=any(%s::uuid[])""",
            ([UUID(value) for value in identifiers],),
        ).fetchall()

    @staticmethod
    def questions(c):
        rows = c.execute("""select q.*,p.id as parameter_id,p.version as parameter_version,
            p.b,p.kind as parameter_kind,p.scale_key,p.activated_at,
            p.retired_at as parameter_retired_at
            from app_private.question_versions q join app_private.question_parameters p
            on p.question_version_id=q.id order by q.id,p.version desc""").fetchall()
        for row in rows:
            row["question_version_id"] = row["id"]
        return rows

    @staticmethod
    def exposed(c, user):
        return {
            str(row["family_key"])
            for row in c.execute(
                """select distinct family_key from app_private.question_exposures where user_id=%s
                union select (pin->>'family_key')::uuid from app_private.exploratory_sessions e
                cross join lateral jsonb_array_elements(e.scope->'questions') pin""",
                (user,),
            ).fetchall()
        }

    @staticmethod
    def session(c, identifier, *, lock=False):
        row = c.execute(
            "select * from app_private.assessments where id=%s" + (" for update" if lock else ""),
            (identifier,),
        ).fetchone()
        if not row:
            raise AssessmentError("assessment_not_found", 404)
        return row

    @staticmethod
    def open_for_goal(c, goal):
        return c.execute(
            """select id from app_private.assessments where goal_id=%s
            and status in ('ACTIVE','PAUSED') limit 1""",
            (goal,),
        ).fetchone()

    @staticmethod
    def current(c):
        return c.execute("""select id from app_private.assessments
            where status in ('ACTIVE','PAUSED')
            order by created_at desc,id desc limit 1""").fetchone()

    @staticmethod
    def create(c, goal_id, config_id, snapshot, now, expires):
        return c.execute(
            """insert into app_private.assessments
            (goal_id,config_id,mode,scope_snapshot,created_at,expires_at)
            values(%s,%s,'INITIAL',%s,%s,%s) returning *""",
            (goal_id, config_id, Jsonb(snapshot), now, expires),
        ).fetchone()

    @staticmethod
    def create_reassessment(c, goal_id, config_id, snapshot, now, expires, baseline_id):
        return c.execute(
            """insert into app_private.assessments
            (goal_id,config_id,mode,baseline_id,scope_snapshot,created_at,expires_at)
            values(%s,%s,'REASSESS',%s,%s,%s,%s) returning *""",
            (goal_id, config_id, baseline_id, Jsonb(snapshot), now, expires),
        ).fetchone()

    @staticmethod
    def add_candidate(c, identifier, q):
        c.execute(
            """insert into app_private.assessment_candidates
            (assessment_id,question_version_id,parameter_id,family_key) values(%s,%s,%s,%s)""",
            (identifier, q["question_version_id"], q["parameter_id"], q["family_key"]),
        )

    @staticmethod
    def add_state(c, identifier, skill, state, info):
        c.execute(
            """insert into app_private.assessment_skill_states
            (assessment_id,skill_id,log_weights,answered_count,diagnosis_state)
            values(%s,%s,%s,%s,%s)""",
            (identifier, skill, Jsonb(list(state.log_weights)), state.answered_count, Jsonb(info)),
        )

    @staticmethod
    def states(c, identifier):
        return c.execute(
            """select * from app_private.assessment_skill_states
            where assessment_id=%s order by skill_id""",
            (identifier,),
        ).fetchall()

    @staticmethod
    def update_state(c, identifier, skill, state, info):
        c.execute(
            """update app_private.assessment_skill_states set log_weights=%s,answered_count=%s,
            diagnosis_state=%s,updated_at=clock_timestamp()
            where assessment_id=%s and skill_id=%s""",
            (Jsonb(list(state.log_weights)), state.answered_count, Jsonb(info), identifier, skill),
        )

    @staticmethod
    def issued(c, identifier, *, lock=False):
        return c.execute(
            """select * from app_private.assessment_items where assessment_id=%s
            and state='ISSUED'"""
            + (" for update" if lock else ""),
            (identifier,),
        ).fetchone()

    @staticmethod
    def candidates(c, identifier):
        return c.execute(
            """select q.*,q.id as question_version_id,p.id as parameter_id,
            p.version as parameter_version,p.b,p.kind as parameter_kind,p.scale_key,p.activated_at,
            p.retired_at as parameter_retired_at from app_private.assessment_candidates a
            join app_private.question_versions q on q.id=a.question_version_id
            join app_private.question_parameters p on p.id=a.parameter_id
            where a.assessment_id=%s order by q.id""",
            (identifier,),
        ).fetchall()

    @staticmethod
    def selection_history(c, identifier):
        return c.execute(
            """select slot_no,question_version_id,is_correct,state
            from app_private.assessment_items where assessment_id=%s order by slot_no""",
            (identifier,),
        ).fetchall()

    @staticmethod
    def issue(c, identifier, q, now, trace):
        order = [option["id"] for option in q["options"]]
        return c.execute(
            """insert into app_private.assessment_items
            (assessment_id,question_version_id,slot_no,option_order,issued_at,selection_trace)
            select %s,%s,coalesce(max(slot_no),0)+1,%s,%s,%s from app_private.assessment_items
            where assessment_id=%s returning *""",
            (identifier, q["question_version_id"], Jsonb(order), now, Jsonb(trace), identifier),
        ).fetchone()

    @staticmethod
    def answer(c, item, option, correct, now):
        c.execute(
            """update app_private.assessment_items set state='ANSWERED',selected_option=%s,
            is_correct=%s,answered_at=%s where id=%s""",
            (option, correct, now, item),
        )

    @staticmethod
    def void(c, item, reason):
        c.execute(
            "update app_private.assessment_items set state='VOID',void_reason=%s where id=%s",
            (reason, item),
        )

    @staticmethod
    def status(c, identifier, status, *, reason=None, now=None):
        c.execute(
            """update app_private.assessments set status=%s,stop_reason=%s,finished_at=%s
            where id=%s""",
            (status, reason, now, identifier),
        )

    @staticmethod
    def result(
        c,
        identifier,
        skill,
        estimate,
        target,
        status,
        kind,
        scale,
        publication,
        reason,
        *,
        knowledge_diagnosis=None,
    ):
        snapshot = {"publication_eligible": publication, "reason": reason}
        if knowledge_diagnosis is not None:
            snapshot["knowledge_diagnosis"] = knowledge_diagnosis
        c.execute(
            """insert into app_private.skill_results(assessment_id,skill_id,theta_hat,
            posterior_sd,evidence_count,target_theta,status,parameter_kind,
            scale_key,diagnosis_snapshot)
            values(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
            (
                identifier,
                skill,
                estimate.eap if publication else None,
                estimate.sd if publication else None,
                estimate.answered_count,
                target,
                status,
                kind,
                scale,
                Jsonb(snapshot),
            ),
        )

    def present(self, c, identifier):
        row = self.session(c, identifier)
        count = sum(x["answered_count"] for x in self.states(c, identifier))
        current = None
        if row["status"] in ("ACTIVE", "PAUSED"):
            item = self.issued(c, identifier)
            if item:
                q = c.execute(
                    "select stem,code_snippet,options,skill_id from app_private.question_versions "
                    "where id=%s",
                    (item["question_version_id"],),
                ).fetchone()
                lookup = {o["id"]: o for o in q["options"]}
                current = {
                    "item_id": item["id"],
                    "number": item["slot_no"],
                    "stem": q["stem"],
                    "code_snippet": q["code_snippet"],
                    "skill_id": q["skill_id"],
                    "options": [
                        {"id": key, "text": lookup[key]["text"]} for key in item["option_order"]
                    ],
                    "expires_at": item["selection_trace"]["expires_at"],
                }
        results = []
        available = False
        if row["status"] == "COMPLETED":
            records = c.execute(
                "select * from app_private.skill_results where assessment_id=%s order by skill_id",
                (identifier,),
            ).fetchall()
            available = bool(records) and all(
                q["diagnosis_snapshot"].get("publication_eligible") for q in records
            )
            results = [
                {
                    "skill_id": q["skill_id"],
                    "evidence_count": q["evidence_count"],
                    "status": q["status"],
                    "theta_hat": q["theta_hat"],
                    "posterior_sd": q["posterior_sd"],
                }
                for q in records
            ]
        # Explicit DTO removes every answer-key field, parameter and internal trace.
        return Session(
            id=row["id"],
            goal_id=row["goal_id"],
            status=row["status"],
            answered_count=count,
            measurement_mode=row["scope_snapshot"]["measurement_mode"],
            current_item=current,
            result_available=available,
            expires_at=row["expires_at"],
            stop_reason=row["stop_reason"],
            results=results,
        ).model_dump(mode="json")

    @staticmethod
    def answered_question_ids(c, identifier):
        return {
            str(row["question_version_id"])
            for row in c.execute(
                "select question_version_id from app_private.assessment_items "
                "where assessment_id=%s and state='ANSWERED'",
                (identifier,),
            ).fetchall()
        }

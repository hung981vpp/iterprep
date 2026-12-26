"""Uncalibrated observations in the existing Assessment module; never writes ability results."""

from datetime import timedelta
from uuid import UUID, uuid4

from psycopg.types.json import Jsonb

from app.assessment.repository import AssessmentError, AssessmentRepository, digest, timestamp
from app.assessment.schemas import Readiness, Session


class ExploratoryService:
    def __init__(self, database):
        self.repo = AssessmentRepository(database)

    @staticmethod
    def row(c, identifier=None):
        if identifier is not None:
            return c.execute(
                "select * from app_private.exploratory_sessions where id=%s", (identifier,)
            ).fetchone()
        return c.execute(
            """select * from app_private.exploratory_sessions where status in ('ACTIVE','PAUSED')
            order by created_at desc,id desc limit 1"""
        ).fetchone()

    def handles(self, user, identifier=None, *, goal=None):
        with self.repo.transaction(user, read_only=True) as c:
            self.repo.authorize(c)
            if goal is not None:
                return bool(
                    c.execute(
                        """select 1 from app_private.learner_goals g
                        join app_private.frameworks f on
                        f.id=g.framework_id where g.id=%s and f.status='DRAFT'""",
                        (goal,),
                    ).fetchone()
                )
            return self.row(c, identifier) is not None

    def prepare(self, c, goal_id):
        goal, skills = self.repo.goal(c, goal_id)
        if not goal["is_current"] or not goal["role_active"] or not goal["technology_active"]:
            raise AssessmentError("framework_unavailable")
        release = c.execute(
            """select e.* from app_private.exploratory_releases e join app_private.frameworks f on
            f.id=e.framework_id where e.framework_id=%s and e.status='ACTIVE' and
            f.status='DRAFT' and f.revision=e.framework_revision""",
            (goal["framework_id"],),
        ).fetchone()
        if release is None:
            raise AssessmentError("exploratory_release_unavailable")
        questions = c.execute(
            """select id,skill_id,family_key,content_hash from app_private.question_versions where
            id=any(%s) and retired_at is null and review_status='APPROVED' and
            validation_status='VALID' and data_scope='RESEARCH' and level=%s and
            %s=any(technologies) order by skill_id,family_key,id""",
            (release["question_ids"], goal["level"], goal["technology"]),
        ).fetchall()
        if len(questions) != len(release["question_ids"]):
            raise AssessmentError("item_withdrawn")
        used = self.repo.exposed(
            c, c.execute("select app_private.current_user_id() id").fetchone()["id"]
        )
        for previous in c.execute("select scope from app_private.exploratory_sessions").fetchall():
            used.update(q["family_key"] for q in previous["scope"]["questions"])
        groups = []
        for skill in skills:
            if not skill["is_active"]:
                raise AssessmentError("framework_skills_unavailable")
            selected = []
            for q in questions:
                family = str(q["family_key"])
                if q["skill_id"] == skill["skill_id"] and family not in used:
                    used.add(family)
                    selected.append({k: str(v) for k, v in q.items()})
                    if len(selected) == release["per_skill"]:
                        break
            if len(selected) != release["per_skill"]:
                raise AssessmentError("candidate_coverage_insufficient")
            groups.append(selected)
        # Balanced round robin, explicitly not adaptive GACAT or a provisional IRT estimate.
        questions = [group[i] for i in range(release["per_skill"]) for group in groups]
        return release, {"questions": questions, "skills": [str(s["skill_id"]) for s in skills]}

    def readiness(self, user, goal_id, mode="INITIAL", baseline_id=None):
        with self.repo.transaction(user) as c:
            self.repo.authorize(c)
            try:
                if mode != "INITIAL" or baseline_id is not None:
                    raise AssessmentError("exploratory_baseline_not_supported")
                if (
                    self.repo.open_for_goal(c, goal_id)
                    or c.execute(
                        """select 1 from app_private.exploratory_sessions
                        where goal_id=%s and status in
                        ('ACTIVE','PAUSED')""",
                        (goal_id,),
                    ).fetchone()
                ):
                    raise AssessmentError("assessment_already_open")
                self.prepare(c, goal_id)
                return Readiness(ready=True, code="exploratory_ready")
            except AssessmentError as e:
                if e.status in (403, 404):
                    raise
                return Readiness(ready=False, code=e.code)

    def restore(self, c, row, now):
        if row["status"] not in ("ACTIVE", "PAUSED"):
            return
        valid = c.execute(
            """select 1 from app_private.exploratory_releases e join app_private.frameworks f on
            f.id=e.framework_id where e.id=%s and e.status='ACTIVE' and
            f.revision=e.framework_revision and f.status='DRAFT'""",
            (row["release_id"],),
        ).fetchone()
        reason = "EXPLORATORY_RELEASE_WITHDRAWN" if not valid else None
        for pin in row["scope"]["questions"]:
            q = c.execute(
                """select 1 from app_private.question_versions where id=%s and content_hash=%s and
                retired_at is null and review_status='APPROVED' and
                validation_status='VALID' and data_scope='RESEARCH'""",
                (UUID(pin["id"]), pin["content_hash"]),
            ).fetchone()
            if not q:
                reason = "ITEM_WITHDRAWN"
                break
        if now >= timestamp(row["expires_at"]):
            reason = "ASSESSMENT_EXPIRED"
        if reason:
            row.update(status="CANCELLED", finished_at=now, stop_reason=reason)
            self.save(c, row)

    @staticmethod
    def save(c, row):
        c.execute(
            """update app_private.exploratory_sessions set
            status=%s,progress=%s,finished_at=%s,stop_reason=%s where id=%s""",
            (
                row["status"],
                Jsonb(row["progress"]),
                row["finished_at"],
                row["stop_reason"],
                row["id"],
            ),
        )

    @staticmethod
    def present(c, row):
        answers = row["progress"]["answers"]
        current = None
        if row["status"] in ("ACTIVE", "PAUSED"):
            pin = row["scope"]["questions"][len(answers)]
            q = c.execute(
                "select stem,code_snippet,options from app_private.question_versions where id=%s",
                (UUID(pin["id"]),),
            ).fetchone()
            current = dict(
                item_id=row["progress"]["item_id"],
                number=len(answers) + 1,
                stem=q["stem"],
                code_snippet=q["code_snippet"],
                options=[dict(id=o["id"], text=o["text"]) for o in q["options"]],
                skill_id=pin["skill_id"],
                expires_at=row["expires_at"],
            )
        summary = []
        if row["status"] == "COMPLETED":
            for skill in row["scope"]["skills"]:
                observed = [a for a in answers if a["skill_id"] == skill]
                summary.append(
                    dict(
                        skill_id=skill,
                        answered=len(observed),
                        correct=sum(a["correct"] for a in observed),
                    )
                )
        return Session(
            id=row["id"],
            goal_id=row["goal_id"],
            status=row["status"],
            answered_count=len(answers),
            measurement_mode="EXPLORATORY",
            current_item=current,
            result_available=False,
            expires_at=row["expires_at"],
            stop_reason=row["stop_reason"],
            exploratory_summary=summary,
        ).model_dump(mode="json")

    def start(self, user, goal_id, key, mode="INITIAL", baseline_id=None):
        if mode != "INITIAL" or baseline_id is not None:
            raise AssessmentError("exploratory_baseline_not_supported")
        return self.command(user, key, "start", {"goal_id": str(goal_id)}, goal_id=goal_id)

    def command(self, user, key, action, payload, identifier=None, goal_id=None):
        operation = "assessment.exploratory." + action
        with self.repo.transaction(user) as c:
            self.repo.authorize(c)
            self.repo.lock_evidence(c)
            self.repo.lock_owner(c, user)
            cached = self.repo.receipt(c, user, operation, key, digest(payload))
            if cached is not None:
                return Session.model_validate(cached)
            now = self.repo.now(c)
            if action == "start":
                if self.repo.current(c) or self.row(c):
                    raise AssessmentError("assessment_already_open")
                release, scope = self.prepare(c, goal_id)
                row = c.execute(
                    """insert into app_private.exploratory_sessions
                    (goal_id,release_id,scope,progress,expires_at)
                    values(%s,%s,%s,%s,%s) returning *""",
                    (
                        goal_id,
                        release["id"],
                        Jsonb(scope),
                        Jsonb(dict(answers=[], item_id=str(uuid4()), issued_at=now.isoformat())),
                        now + timedelta(seconds=release["session_seconds"]),
                    ),
                ).fetchone()
            else:
                row = self.row(c, identifier)
                if row is None:
                    raise AssessmentError("assessment_not_found", 404)
                self.restore(c, row, now)
                if row["status"] == "CANCELLED":
                    return Session.model_validate(self.present(c, row))
                if row["status"] == "COMPLETED":
                    raise AssessmentError("assessment_terminal")
                if action == "answer":
                    if row["status"] != "ACTIVE":
                        raise AssessmentError("assessment_not_active")
                    if str(payload["item_id"]) != row["progress"]["item_id"]:
                        raise AssessmentError("item_not_current")
                    pin = row["scope"]["questions"][len(row["progress"]["answers"])]
                    q = c.execute(
                        """select options,correct_option from app_private.question_versions
                        where id=%s""",
                        (UUID(pin["id"]),),
                    ).fetchone()
                    if payload["option_id"] not in {o["id"] for o in q["options"]}:
                        raise AssessmentError("invalid_option", 422)
                    row["progress"]["answers"].append(
                        dict(
                            skill_id=pin["skill_id"],
                            question_id=pin["id"],
                            option_id=payload["option_id"],
                            correct=payload["option_id"] == q["correct_option"],
                            answered_at=now.isoformat(),
                            response_time_ms=max(
                                0,
                                int(
                                    (now - timestamp(row["progress"]["issued_at"])).total_seconds()
                                    * 1000
                                ),
                            ),
                        )
                    )
                    row["progress"]["item_id"] = str(uuid4())
                    row["progress"]["issued_at"] = now.isoformat()
                    if len(row["progress"]["answers"]) == len(row["scope"]["questions"]):
                        row.update(
                            status="COMPLETED",
                            finished_at=now,
                            stop_reason="EXPLORATORY_FIXED_COVERAGE",
                        )
                elif action == "cancel":
                    row.update(status="CANCELLED", finished_at=now, stop_reason="USER_CANCELLED")
                elif action == "pause" and row["status"] == "ACTIVE":
                    row["status"] = "PAUSED"
                elif action == "resume" and row["status"] == "PAUSED":
                    row["status"] = "ACTIVE"
                elif action not in ("next",):
                    raise AssessmentError("stop_condition_not_met")
                self.save(c, row)
            result = self.present(c, row)
            if action == "answer":
                result["accepted_item_id"] = str(payload["item_id"])
            self.repo.record(
                c,
                user,
                operation,
                key,
                digest(payload),
                row["id"],
                result,
                entity="exploratory_sessions",
            )
            return Session.model_validate(result)

    def get(self, user, identifier=None):
        with self.repo.transaction(user) as c:
            self.repo.authorize(c)
            self.repo.lock_evidence(c)
            self.repo.lock_owner(c, user)
            row = self.row(c, identifier)
            if row is None:
                raise AssessmentError("assessment_not_found", 404)
            self.restore(c, row, self.repo.now(c))
            return Session.model_validate(self.present(c, row))

    def history(self, c, goal_id, limit, cursor):
        return c.execute(
            """select id,'INITIAL' as mode,null::uuid
            baseline_id,status,created_at,finished_at,stop_reason from
            app_private.exploratory_sessions where goal_id=%s and (%s::uuid is null
            or id<%s) order by id desc limit %s""",
            (goal_id, cursor, cursor, limit),
        ).fetchall()

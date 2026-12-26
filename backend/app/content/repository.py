import hashlib
from uuid import UUID

from psycopg.types.json import Jsonb

from app.content.schemas import CareerRole, Framework, FrameworkPage, Goal, GoalPage, Technology
from app.core.database import ModuleDatabase


class CareerError(Exception):
    def __init__(self, code: str, status: int):
        self.code = code
        self.status = status


FRAMEWORK_COLUMNS = """f.id,f.career_role_id,r.name as role,f.level,f.technology,
    t.name as technology_name,f.version,
    case when f.status='DRAFT' then 'EXPLORATORY' else 'CALIBRATED' end as measurement_mode,
    coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'weight',fs.weight,
        'target_theta',fs.target_theta,'is_required',fs.is_required) order by s.name,s.id)
        from app_private.framework_skills fs join app_private.skills s on s.id=fs.skill_id
        where fs.framework_id=f.id),'[]') as skills"""
FRAMEWORK_JOINS = """ from app_private.frameworks f
    join app_private.career_roles r on r.id=f.career_role_id
    join app_private.technologies t on t.code=f.technology """


class CareerRepository:
    def __init__(self, database: ModuleDatabase):
        self.database = database

    @staticmethod
    def _authorize(connection):
        if not connection.execute(
            "select app_private.has_app_role('learner') as allowed"
        ).fetchone()["allowed"]:
            raise CareerError("forbidden", 403)

    def roles(self, user: UUID) -> list[CareerRole]:
        with self.database.transaction(user) as c:
            self._authorize(c)
            return [
                CareerRole(**r)
                for r in c.execute(
                    "select id,code,name from app_private.career_roles "
                    "where is_active order by name,id"
                ).fetchall()
            ]

    def technologies(self, user: UUID) -> list[Technology]:
        with self.database.transaction(user) as c:
            self._authorize(c)
            return [
                Technology(**r)
                for r in c.execute(
                    "select code,name from app_private.technologies "
                    "where is_active order by name,code"
                ).fetchall()
            ]

    def frameworks(
        self,
        user: UUID,
        limit: int,
        cursor: UUID | None,
        role_id: UUID | None,
        level: str | None,
        technology: str | None,
    ) -> FrameworkPage:
        with self.database.transaction(user) as c:
            self._authorize(c)
            rows = c.execute(
                "select "
                + FRAMEWORK_COLUMNS
                + FRAMEWORK_JOINS
                + """where (f.status='PUBLISHED' or
                app_private.exploratory_framework_available(f.id)) and r.is_active and t.is_active
                and (%s::uuid is null or f.id>%s) and (%s::uuid is null or r.id=%s)
                and (%s::text is null or f.level=%s) and (%s::text is null or f.technology=%s)
                order by f.id limit %s""",
                (cursor, cursor, role_id, role_id, level, level, technology, technology, limit + 1),
            ).fetchall()
            return FrameworkPage(
                items=[Framework(**r) for r in rows[:limit]],
                next_cursor=rows[limit - 1]["id"] if len(rows) > limit else None,
            )

    def framework(self, user: UUID, framework_id: UUID) -> Framework:
        with self.database.transaction(user) as c:
            self._authorize(c)
            row = c.execute(
                "select "
                + FRAMEWORK_COLUMNS
                + FRAMEWORK_JOINS
                + """where f.id=%s and (f.status='PUBLISHED' or
                app_private.exploratory_framework_available(f.id)) and r.is_active
                and t.is_active""",
                (framework_id,),
            ).fetchone()
            if not row:
                raise CareerError("framework_not_found", 404)
            return Framework(**row)

    @staticmethod
    def _goal(connection, goal_id: UUID) -> Goal:
        row = connection.execute(
            "select g.id as goal_id,g.is_current,g.created_at,"
            + FRAMEWORK_COLUMNS
            + FRAMEWORK_JOINS
            + " join app_private.learner_goals g on g.framework_id=f.id where g.id=%s",
            (goal_id,),
        ).fetchone()
        if not row:
            raise CareerError("goal_not_found", 404)
        return CareerRepository._goal_row(row)

    @staticmethod
    def _goal_row(row) -> Goal:
        row = dict(row)
        return Goal(
            id=row.pop("goal_id"),
            is_current=row.pop("is_current"),
            created_at=row.pop("created_at"),
            framework=Framework(**row),
        )

    def goals(self, user: UUID, limit: int, cursor: UUID | None) -> GoalPage:
        with self.database.transaction(user) as c:
            self._authorize(c)
            anchor = None
            if cursor:
                anchor = c.execute(
                    "select created_at,id from app_private.learner_goals where id=%s", (cursor,)
                ).fetchone()
                if not anchor:
                    raise CareerError("invalid_cursor", 422)
            rows = c.execute(
                "select g.id as goal_id,g.is_current,g.created_at,"
                + FRAMEWORK_COLUMNS
                + FRAMEWORK_JOINS
                + """join app_private.learner_goals g on g.framework_id=f.id
                where (%s::timestamptz is null or (g.created_at,g.id)<(%s,%s))
                order by g.created_at desc,g.id desc limit %s""",
                (
                    anchor["created_at"] if anchor else None,
                    anchor["created_at"] if anchor else None,
                    cursor,
                    limit + 1,
                ),
            ).fetchall()
            return GoalPage(
                items=[self._goal_row(r) for r in rows[:limit]],
                next_cursor=rows[limit - 1]["goal_id"] if len(rows) > limit else None,
            )

    def select_goal(self, user: UUID, framework_id: UUID, key: UUID) -> Goal:
        request_hash = hashlib.sha256(str(framework_id).encode()).hexdigest()
        with self.database.transaction(user) as c:
            # Same-user lock serializes receipts and the one-current-goal switch.
            c.execute(
                "select pg_advisory_xact_lock(hashtextextended(%s,0))", ("goal:" + str(user),)
            )
            self._authorize(c)
            receipt = c.execute(
                """select request_hash,response_meta from app_private.request_receipts
                where user_id=%s and operation='goal.select' and idempotency_key=%s""",
                (user, key),
            ).fetchone()
            if receipt:
                if receipt["request_hash"] != request_hash:
                    raise CareerError("idempotency_conflict", 409)
                return Goal.model_validate(receipt["response_meta"])
            row = c.execute(
                "select f.id"
                + FRAMEWORK_JOINS
                + """where f.id=%s and (f.status='PUBLISHED' or
                app_private.exploratory_framework_available(f.id)) and r.is_active
                and t.is_active""",
                (framework_id,),
            ).fetchone()
            if not row:
                raise CareerError("framework_not_found", 404)
            c.execute(
                "update app_private.learner_goals set is_current=false "
                "where user_id=%s and is_current",
                (user,),
            )
            goal_id = c.execute(
                """insert into app_private.learner_goals(user_id,framework_id) values(%s,%s)
                on conflict(user_id,framework_id) do update set is_current=true returning id""",
                (user, framework_id),
            ).fetchone()["id"]
            result = self._goal(c, goal_id)
            c.execute(
                """insert into app_private.request_receipts
                (user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
                values(%s,'goal.select',%s,%s,%s,%s)""",
                (user, key, request_hash, goal_id, Jsonb(result.model_dump(mode="json"))),
            )
            c.execute(
                """insert into app_private.audit_events
                (actor_user_id,action,entity_type,entity_id,outcome)
                values(%s,'goal.select','learner_goals',%s,'SUCCESS')""",
                (user, goal_id),
            )
            return result

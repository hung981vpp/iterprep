import hashlib
import json
from contextlib import contextmanager
from uuid import NAMESPACE_URL, UUID, uuid5

from psycopg.types.json import Jsonb

from app.content.authoring_schemas import (
    ExpectedRevision,
    FrameworkCreate,
    FrameworkPage,
    FrameworkRecord,
    PublicationCheck,
    PublicationIssue,
    SkillCreate,
    SkillPage,
    SkillRecord,
    SkillUpdate,
    TechnologyCreate,
    TechnologyPage,
    TechnologyRecord,
    TechnologyUpdate,
)
from app.content.repository import FRAMEWORK_COLUMNS, FRAMEWORK_JOINS
from app.core.database import DatabaseUnavailable, ModuleDatabase


class ContentError(Exception):
    def __init__(self, code: str, status: int, *, issues=None):
        self.code, self.status, self.issues = code, status, issues


ADMIN_COLUMNS = """,f.status,f.revision,f.created_by,f.created_at,f.published_at,
    f.approved_by,f.approval_note,
    coalesce(to_jsonb(f)->'review_content','{}'::jsonb) as review_content"""
SKILL_COLUMNS = "id,code,name,description,misconceptions,is_active"
# Keep existing reads and writes without a description usable before the additive migration.
TECHNOLOGY_COLUMNS = "code,name,to_jsonb(technologies)->>'description' as description,is_active"


class ContentRepository:
    def __init__(self, database: ModuleDatabase):
        self.database = database

    @contextmanager
    def transaction(self, user: UUID, *, expert: bool = False):
        try:
            with self.database.transaction(user) as c:
                roles = c.execute("""select app_private.has_app_role('expert') as expert,
                    app_private.has_app_role('admin') as admin""").fetchone()
                if not roles["expert"] and (expert or not roles["admin"]):
                    raise ContentError("expert_required" if expert else "content_forbidden", 403)
                yield c
        except DatabaseUnavailable as error:
            sqlstate = getattr(error.__cause__, "sqlstate", None)
            if sqlstate == "23505":
                raise ContentError("content_conflict", 409) from None
            if sqlstate in ("23503", "23514", "22003"):
                raise ContentError("content_constraint", 409) from None
            raise

    @staticmethod
    def audit(c, user, action, entity, entity_id=None, details=None):
        if entity_id is None:
            entity_id = uuid5(NAMESPACE_URL, f"tn247:{entity}:{details['code']}")
        c.execute(
            """insert into app_private.audit_events
            (actor_user_id,action,entity_type,entity_id,details,outcome)
            values(%s,%s,%s,%s,%s,'SUCCESS')""",
            (user, action, entity, entity_id, Jsonb(details or {})),
        )

    def roles(self, user):
        with self.transaction(user) as c:
            return c.execute(
                "select id,code,name,is_active from app_private.career_roles order by name,id"
            ).fetchall()

    def technologies(self, user, limit, cursor, active):
        with self.transaction(user) as c:
            rows = c.execute(
                "select "
                + TECHNOLOGY_COLUMNS
                + """ from app_private.technologies
                where (%s::text is null or code>%s) and (%s::boolean is null or is_active=%s)
                order by code limit %s""",
                (cursor, cursor, active, active, limit + 1),
            ).fetchall()
            return TechnologyPage(
                items=rows[:limit],
                next_cursor=rows[limit - 1]["code"] if len(rows) > limit else None,
            )

    def create_technology(self, user, data: TechnologyCreate):
        with self.transaction(user) as c:
            has_description = data.description is not None
            row = c.execute(
                (
                    "insert into app_private.technologies(code,name,description) values(%s,%s,%s)"
                    if has_description
                    else "insert into app_private.technologies(code,name) values(%s,%s)"
                )
                + " returning "
                + TECHNOLOGY_COLUMNS,
                (data.code, data.name, data.description)
                if has_description
                else (data.code, data.name),
            ).fetchone()
            self.audit(
                c, user, "content.technology.create", "technologies", details={"code": data.code}
            )
            return TechnologyRecord(**row)

    def update_technology(self, user, code, data: TechnologyUpdate):
        with self.transaction(user) as c:
            if not c.execute(
                "select code from app_private.technologies where code=%s for update", (code,)
            ).fetchone():
                raise ContentError("technology_not_found", 404)
            values = data.model_dump(exclude_unset=True)
            row = self._update(c, "technologies", "code", code, values, TECHNOLOGY_COLUMNS)
            self.audit(
                c,
                user,
                "content.technology.update",
                "technologies",
                details={"code": code, "fields": sorted(values)},
            )
            return TechnologyRecord(**row)

    def skills(self, user, limit, cursor, active):
        with self.transaction(user) as c:
            rows = c.execute(
                "select "
                + SKILL_COLUMNS
                + """ from app_private.skills
                where (%s::uuid is null or id>%s) and (%s::boolean is null or is_active=%s)
                order by id limit %s""",
                (cursor, cursor, active, active, limit + 1),
            ).fetchall()
            return SkillPage(
                items=rows[:limit], next_cursor=rows[limit - 1]["id"] if len(rows) > limit else None
            )

    def create_skill(self, user, data: SkillCreate):
        with self.transaction(user) as c:
            row = c.execute(
                """insert into app_private.skills(code,name,description,misconceptions)
                values(%s,%s,%s,%s) returning """
                + SKILL_COLUMNS,
                (data.code, data.name, data.description, Jsonb(data.misconceptions)),
            ).fetchone()
            self.audit(c, user, "content.skill.create", "skills", row["id"])
            return SkillRecord(**row)

    def update_skill(self, user, skill_id, data: SkillUpdate):
        with self.transaction(user) as c:
            if not c.execute(
                "select id from app_private.skills where id=%s for update", (skill_id,)
            ).fetchone():
                raise ContentError("skill_not_found", 404)
            values = data.model_dump(exclude_unset=True)
            if "misconceptions" in values:
                values["misconceptions"] = Jsonb(values["misconceptions"])
            row = self._update(c, "skills", "id", skill_id, values, SKILL_COLUMNS)
            self.audit(
                c, user, "content.skill.update", "skills", skill_id, {"fields": sorted(values)}
            )
            return SkillRecord(**row)

    @staticmethod
    def _update(c, table, key, identifier, values, columns):
        # Identifiers come only from these internal allowlists, never HTTP field names.
        allowed = {
            "technologies": {"name", "description", "is_active"},
            "skills": {"name", "description", "misconceptions", "is_active"},
        }
        if table not in allowed or not values or not set(values) <= allowed[table]:
            raise ValueError("Unsupported catalog mutation")
        assignments = ",".join(f"{name}=%s" for name in values)
        return c.execute(
            f"update app_private.{table} set {assignments} where {key}=%s returning {columns}",
            (*values.values(), identifier),
        ).fetchone()

    @staticmethod
    def _framework(c, identifier):
        row = c.execute(
            "select " + FRAMEWORK_COLUMNS + ADMIN_COLUMNS + FRAMEWORK_JOINS + "where f.id=%s",
            (identifier,),
        ).fetchone()
        if not row:
            raise ContentError("framework_not_found", 404)
        return FrameworkRecord(**row)

    def framework(self, user, identifier):
        with self.transaction(user) as c:
            return self._framework(c, identifier)

    def frameworks(self, user, limit, cursor, status, role_id, level, technology):
        with self.transaction(user) as c:
            rows = c.execute(
                "select "
                + FRAMEWORK_COLUMNS
                + ADMIN_COLUMNS
                + FRAMEWORK_JOINS
                + """
                where (%s::uuid is null or f.id>%s) and (%s::text is null or f.status=%s)
                and (%s::uuid is null or f.career_role_id=%s) and (%s::text is null or f.level=%s)
                and (%s::text is null or f.technology=%s) order by f.id limit %s""",
                (
                    cursor,
                    cursor,
                    status,
                    status,
                    role_id,
                    role_id,
                    level,
                    level,
                    technology,
                    technology,
                    limit + 1,
                ),
            ).fetchall()
            return FrameworkPage(
                items=rows[:limit], next_cursor=rows[limit - 1]["id"] if len(rows) > limit else None
            )

    @staticmethod
    def _lock(c, identifier, expected=None, status=None):
        row = c.execute(
            "select * from app_private.frameworks where id=%s for update", (identifier,)
        ).fetchone()
        if not row:
            raise ContentError("framework_not_found", 404)
        if expected is not None and row["revision"] != expected:
            raise ContentError("revision_conflict", 409)
        if status is not None and row["status"] != status:
            raise ContentError("framework_state_conflict", 409)
        return row

    @staticmethod
    def _family_lock(c, row):
        c.execute(
            "select pg_advisory_xact_lock(hashtextextended(%s,0))",
            (
                "content.framework:"
                + str(row["career_role_id"])
                + ":"
                + row["level"]
                + ":"
                + row["technology"],
            ),
        )

    @staticmethod
    def _check_skills(c, skills):
        ids = [str(s.skill_id) for s in skills]
        rows = c.execute(
            "select id,is_active from app_private.skills "
            "where id=any(%s::uuid[]) order by id for share",
            (ids,),
        ).fetchall()
        if len(rows) != len(ids):
            raise ContentError("unknown_skill", 422)

    @staticmethod
    def _replace_skills(c, identifier, skills):
        c.execute("delete from app_private.framework_skills where framework_id=%s", (identifier,))
        if skills:
            c.execute(
                """insert into app_private.framework_skills
                (framework_id,skill_id,weight,target_theta,is_required)
                select %s,(e->>'skill_id')::uuid,(e->>'weight')::numeric,
                    (e->>'target_theta')::float8,(e->>'is_required')::boolean
                from jsonb_array_elements(%s::jsonb) e""",
                (identifier, Jsonb([s.model_dump(mode="json") for s in skills])),
            )

    def _new(self, c, user, data):
        row = data.model_dump()
        self._family_lock(c, row)
        role = c.execute(
            "select id from app_private.career_roles where id=%s for share", (data.career_role_id,)
        ).fetchone()
        tech = c.execute(
            "select code from app_private.technologies where code=%s for share", (data.technology,)
        ).fetchone()
        if not role or not tech:
            raise ContentError("unknown_catalog_reference", 422)
        self._check_skills(c, data.skills)
        version = c.execute(
            """select coalesce(max(version),0)+1 as n from app_private.frameworks
            where career_role_id=%s and level=%s and technology=%s""",
            (data.career_role_id, data.level, data.technology),
        ).fetchone()["n"]
        identifier = c.execute(
            """insert into app_private.frameworks
            (career_role_id,level,technology,version,created_by)
            values(%s,%s,%s,%s,%s) returning id""",
            (data.career_role_id, data.level, data.technology, version, user),
        ).fetchone()["id"]
        self._replace_skills(c, identifier, data.skills)
        if data.review_content is not None:
            c.execute(
                "update app_private.frameworks set review_content=%s where id=%s",
                (Jsonb(data.review_content), identifier),
            )
        return self._framework(c, identifier)

    def create_framework(self, user, data: FrameworkCreate | ExpectedRevision, key, *, source=None):
        operation = "content.framework.clone" if source else "content.framework.create"
        payload = {"body": data.model_dump(mode="json"), "source": str(source) if source else None}
        request_hash = hashlib.sha256(
            json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
        ).hexdigest()
        with self.transaction(user) as c:
            c.execute(
                "select pg_advisory_xact_lock(hashtextextended(%s,0))",
                (operation + ":" + str(user) + ":" + str(key),),
            )
            receipt = c.execute(
                """select request_hash,response_meta from app_private.request_receipts
                where user_id=%s and operation=%s and idempotency_key=%s""",
                (user, operation, key),
            ).fetchone()
            if receipt:
                if receipt["request_hash"] != request_hash:
                    raise ContentError("idempotency_conflict", 409)
                return FrameworkRecord.model_validate(receipt["response_meta"])
            if source:
                self._lock(c, source, data.expected_revision)
                original = self._framework(c, source)
                data = FrameworkCreate(
                    career_role_id=original.career_role_id,
                    level=original.level,
                    technology=original.technology,
                    skills=[
                        {
                            "skill_id": s.id,
                            "weight": s.weight,
                            "target_theta": s.target_theta,
                            "is_required": s.is_required,
                        }
                        for s in original.skills
                    ],
                    review_content=original.review_content or None,
                )
            result = self._new(c, user, data)
            c.execute(
                """insert into app_private.request_receipts
                (user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
                values(%s,%s,%s,%s,%s,%s)""",
                (
                    user,
                    operation,
                    key,
                    request_hash,
                    result.id,
                    Jsonb(result.model_dump(mode="json")),
                ),
            )
            return result

    def update_framework(self, user, identifier, data):
        with self.transaction(user) as c:
            self._lock(c, identifier, data.expected_revision, "DRAFT")
            self._check_skills(c, data.skills)
            c.execute(
                "update app_private.frameworks set revision=revision where id=%s", (identifier,)
            )
            self._replace_skills(c, identifier, data.skills)
            if data.review_content is not None:
                c.execute(
                    "update app_private.frameworks set review_content=%s where id=%s",
                    (Jsonb(data.review_content), identifier),
                )
            return self._framework(c, identifier)

    def delete_framework(self, user, identifier, expected):
        with self.transaction(user) as c:
            self._lock(c, identifier, expected, "DRAFT")
            c.execute(
                "delete from app_private.framework_skills where framework_id=%s", (identifier,)
            )
            c.execute("delete from app_private.frameworks where id=%s", (identifier,))

    @staticmethod
    def _publication_check(c, row):
        issues = []

        def issue(code, message, skill_id=None):
            issues.append(PublicationIssue(code=code, message=message, skill_id=skill_id))

        if row["status"] != "DRAFT":
            issue("not_draft", "Only a draft can be published.")
        # Consistent lock order: parent, family, role, technology, skills sorted by ID.
        role = c.execute(
            "select is_active from app_private.career_roles where id=%s for share",
            (row["career_role_id"],),
        ).fetchone()
        tech = c.execute(
            "select is_active from app_private.technologies where code=%s for share",
            (row["technology"],),
        ).fetchone()
        if not role or not role["is_active"]:
            issue("inactive_role", "Career role must be active.")
        if not tech or not tech["is_active"]:
            issue("inactive_technology", "Technology must be active.")
        skills = c.execute(
            """select s.id,s.is_active,fs.target_theta from app_private.framework_skills fs
            join app_private.skills s on s.id=fs.skill_id where fs.framework_id=%s
            order by s.id for share of s""",
            (row["id"],),
        ).fetchall()
        if not skills:
            issue("empty_framework", "Add at least one skill with explicit weight and target.")
        for skill in skills:
            if skill["target_theta"] is None:
                issue(
                    "missing_target",
                    "Set an evidence-based target before publication.",
                    skill["id"],
                )
            if not skill["is_active"]:
                issue("inactive_skill", "Framework skills must be active.", skill["id"])
        existing = c.execute(
            """select id from app_private.frameworks where career_role_id=%s
            and level=%s and technology=%s and status='PUBLISHED' and id<>%s""",
            (row["career_role_id"], row["level"], row["technology"], row["id"]),
        ).fetchone()
        if existing:
            issue("published_version_exists", "Retire the current published version first.")
        return PublicationCheck(
            framework_id=row["id"], revision=row["revision"], ready=not issues, issues=issues
        )

    def publication_check(self, user, identifier):
        with self.transaction(user) as c:
            row = self._lock(c, identifier)
            self._family_lock(c, row)
            return self._publication_check(c, row)

    def publish(self, user, identifier, data):
        with self.transaction(user, expert=True) as c:
            row = self._lock(c, identifier, data.expected_revision, "DRAFT")
            self._family_lock(c, row)
            report = self._publication_check(c, row)
            if not report.ready:
                raise ContentError("publication_not_ready", 422, issues=report.issues)
            c.execute(
                """update app_private.frameworks set status='PUBLISHED',approved_by=%s,
                approval_note=%s where id=%s""",
                (user, data.approval_note, identifier),
            )
            return self._framework(c, identifier)

    def retire(self, user, identifier, expected):
        with self.transaction(user) as c:
            row = self._lock(c, identifier, expected, "PUBLISHED")
            self._family_lock(c, row)
            c.execute(
                "update app_private.frameworks set status='RETIRED' where id=%s", (identifier,)
            )
            return self._framework(c, identifier)

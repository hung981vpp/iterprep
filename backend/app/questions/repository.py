import hashlib
import json
from uuid import uuid4

from psycopg.types.json import Jsonb

from app.content.authoring_repository import ContentError, ContentRepository
from app.questions.schemas import (
    AuthoringMeta,
    QuestionBody,
    QuestionCreate,
    QuestionPage,
    QuestionRecord,
    QuestionSummary,
    QuestionUpdate,
    ReviewRequest,
)

SUMMARY = """q.id,q.question_key,q.family_key,q.version,q.revision,q.skill_id,
    s.code as skill_code,s.name as skill_name,q.level,q.technologies,q.stem,q.review_status,
    q.validation_status,q.origin,q.data_scope,q.retired_at"""
JOIN = " from app_private.question_versions q join app_private.skills s on s.id=q.skill_id "


def digest(value):
    return hashlib.sha256(
        json.dumps(
            value, sort_keys=True, ensure_ascii=False, separators=(",", ":"), default=str
        ).encode()
    ).hexdigest()


class QuestionRepository(ContentRepository):
    def listing(
        self,
        user,
        *,
        limit=30,
        cursor=None,
        search=None,
        skill_id=None,
        technology=None,
        level=None,
        status=None,
        question_key=None,
    ):
        with self.transaction(user) as c:
            rows = c.execute(
                "select "
                + SUMMARY
                + JOIN
                + """where
                (%s::uuid is null or q.id>%s) and
                (%s::text is null or position(lower(%s) in lower(q.stem))>0) and
                (%s::uuid is null or q.skill_id=%s) and
                (%s::text is null or %s=any(q.technologies)) and
                (%s::text is null or q.level=%s) and
                (%s::text is null or (%s='RETIRED' and q.retired_at is not null)
                    or (q.review_status=%s and q.retired_at is null)) and
                (%s::uuid is null or q.question_key=%s) order by q.id limit %s""",
                (
                    cursor,
                    cursor,
                    search,
                    search,
                    skill_id,
                    skill_id,
                    technology,
                    technology,
                    level,
                    level,
                    status,
                    status,
                    status,
                    question_key,
                    question_key,
                    limit + 1,
                ),
            ).fetchall()
            return QuestionPage(
                items=[QuestionSummary(**r) for r in rows[:limit]],
                next_cursor=rows[limit - 1]["id"] if len(rows) > limit else None,
            )

    @staticmethod
    def _question(c, identifier):
        row = c.execute(
            "select q.*,s.code as skill_code,s.name as skill_name" + JOIN + "where q.id=%s",
            (identifier,),
        ).fetchone()
        if row is None:
            raise ContentError("question_not_found", 404)
        row["references"] = c.execute(
            """select id,chunk_id,reference_url,title,locator,
            license_note,note from app_private.question_sources
            where question_version_id=%s order by id""",
            (identifier,),
        ).fetchall()
        row["reviews"] = c.execute(
            """select id,reviewer_id,question_revision,decision,reason,
            rubric,created_at from app_private.question_reviews
            where question_version_id=%s order by created_at,id""",
            (identifier,),
        ).fetchall()
        row["parameters"] = c.execute(
            """select id,version,scale_key,b,kind,evidence_ref,
            activated_at,retired_at from app_private.question_parameters
            where question_version_id=%s order by version""",
            (identifier,),
        ).fetchall()
        row["history"] = c.execute(
            """select id,version,revision,review_status,retired_at
            from app_private.question_versions where question_key=%s
            order by version desc limit 100""",
            (row["question_key"],),
        ).fetchall()
        return QuestionRecord(**row)

    def get(self, user, identifier):
        with self.transaction(user) as c:
            return self._question(c, identifier)

    @staticmethod
    def _question_lock(c, identifier, expected=None, states=None):
        row = c.execute(
            "select * from app_private.question_versions where id=%s for update", (identifier,)
        ).fetchone()
        if row is None:
            raise ContentError("question_not_found", 404)
        if expected is not None and row["revision"] != expected:
            raise ContentError("revision_conflict", 409)
        if row["retired_at"] is not None or (states and row["review_status"] not in states):
            raise ContentError("question_state_conflict", 409)
        return row

    def _command(self, user, key, operation, payload, run, *, expert=False):
        fingerprint = digest(payload)
        with self.transaction(user, expert=expert) as c:
            c.execute("select pg_advisory_xact_lock_shared(247,8)")
            # Fence BEFORE receipt/question/family/row locks (including FK key-share conflicts).
            c.execute("select pg_advisory_xact_lock(247,5)")
            c.execute(
                "select pg_advisory_xact_lock(hashtextextended(%s,0))",
                (f"{operation}:{user}:{key}",),
            )
            receipt = c.execute(
                """select request_hash,response_meta from app_private.request_receipts
                where user_id=%s and operation=%s and idempotency_key=%s""",
                (user, operation, key),
            ).fetchone()
            if receipt:
                if receipt["request_hash"] != fingerprint:
                    raise ContentError("idempotency_conflict", 409)
                return QuestionRecord.model_validate(receipt["response_meta"])
            result = run(c)
            self.audit(
                c,
                user,
                operation,
                "question_versions",
                result.id,
                {"revision": result.revision, "status": result.review_status},
            )
            c.execute(
                """insert into app_private.request_receipts
                (user_id,operation,idempotency_key,request_hash,resource_id,response_meta)
                values(%s,%s,%s,%s,%s,%s)""",
                (
                    user,
                    operation,
                    key,
                    fingerprint,
                    result.id,
                    Jsonb(result.model_dump(mode="json")),
                ),
            )
            return result

    @staticmethod
    def _taxonomy(c, body):
        skill = c.execute(
            "select is_active from app_private.skills where id=%s for share", (body.skill_id,)
        ).fetchone()
        techs = c.execute(
            """select code from app_private.technologies
            where code=any(%s::text[]) and is_active order by code for share""",
            (body.technologies,),
        ).fetchall()
        if not skill or not skill["is_active"] or len(techs) != len(body.technologies):
            raise ContentError("inactive_question_taxonomy", 422)

    @staticmethod
    def _references(c, identifier, references):
        c.execute(
            "delete from app_private.question_sources where question_version_id=%s", (identifier,)
        )
        for source in references:
            c.execute(
                """insert into app_private.question_sources
                (question_version_id,chunk_id,reference_url,title,locator,license_note,note)
                values(%s,%s,%s,%s,%s,%s,%s)""",
                (
                    identifier,
                    source.chunk_id,
                    source.reference_url,
                    source.title,
                    source.locator,
                    source.license_note,
                    source.note,
                ),
            )

    def _insert(
        self,
        c,
        user,
        body,
        *,
        family,
        question_key=None,
        origin="EXPERT",
        ai_run_id=None,
        batch_id=None,
        data_scope="OPERATIONAL",
    ):
        self._taxonomy(c, body)
        question_key = question_key or uuid4()
        c.execute(
            "select pg_advisory_xact_lock(hashtextextended(%s,0))",
            ("question.version:" + str(question_key),),
        )
        version = c.execute(
            """select coalesce(max(version),0)+1 as version
            from app_private.question_versions where question_key=%s""",
            (question_key,),
        ).fetchone()["version"]
        identifier = c.execute(
            """insert into app_private.question_versions
            (question_key,version,family_key,skill_id,level,technologies,kind,origin,stem,
            code_snippet,options,distractor_tags,correct_option,explanation,content_hash,
            created_by,ai_run_id,external_batch_id,data_scope,authoring_meta)
            values(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
            returning id""",
            (
                question_key,
                version,
                family,
                body.skill_id,
                body.level,
                body.technologies,
                body.kind,
                origin,
                body.stem,
                body.code_snippet,
                Jsonb([o.model_dump() for o in body.options]),
                Jsonb(body.distractor_tags),
                body.correct_option,
                body.explanation,
                digest(body.model_dump(mode="json")),
                user,
                ai_run_id,
                batch_id,
                data_scope,
                Jsonb(
                    body.authoring_meta.model_dump(mode="json")
                    | (
                        {"validation_scope": "STRUCTURAL_ONLY_SEMANTIC_UNKNOWN"}
                        if origin == "AI"
                        else {}
                    )
                ),
            ),
        ).fetchone()["id"]
        self._references(c, identifier, body.references)
        return self._question(c, identifier)

    def create(self, user, body: QuestionCreate, key):
        return self._command(
            user,
            key,
            "question.create",
            body.model_dump(mode="json"),
            lambda c: self._insert(c, user, body, family=body.family_key),
            expert=True,
        )

    def update(self, user, identifier, body: QuestionUpdate, key):
        def run(c):
            old = self._question_lock(c, identifier, body.expected_revision, {"DRAFT", "REVISE"})
            self._taxonomy(c, body)
            c.execute(
                """update app_private.question_versions set skill_id=%s,level=%s,
                technologies=%s,kind=%s,stem=%s,code_snippet=%s,options=%s,distractor_tags=%s,
                correct_option=%s,explanation=%s,authoring_meta=%s,content_hash=%s,
                review_status='DRAFT',validation_status='DRAFT' where id=%s""",
                (
                    body.skill_id,
                    body.level,
                    body.technologies,
                    body.kind,
                    body.stem,
                    body.code_snippet,
                    Jsonb([o.model_dump() for o in body.options]),
                    Jsonb(body.distractor_tags),
                    body.correct_option,
                    body.explanation,
                    Jsonb(
                        body.authoring_meta.model_dump(mode="json")
                        | (
                            {"validation_scope": "STRUCTURAL_ONLY_SEMANTIC_UNKNOWN"}
                            if old["origin"] == "AI"
                            else {}
                        )
                    ),
                    digest(body.model_dump(mode="json", exclude={"expected_revision"})),
                    identifier,
                ),
            )
            self._references(c, identifier, body.references)
            return self._question(c, identifier)

        return self._command(
            user,
            key,
            "question.update",
            {"id": str(identifier), "body": body.model_dump(mode="json")},
            run,
        )

    def clone(self, user, identifier, expected, key):
        def run(c):
            row = self._question_lock(c, identifier, expected)
            original = self._question(c, identifier).model_dump(mode="json")
            values = {k: original[k] for k in QuestionBody.model_fields}
            values["authoring_meta"] = {
                k: v for k, v in values["authoring_meta"].items() if k in AuthoringMeta.model_fields
            }
            values["references"] = [
                {k: v for k, v in r.items() if k != "id"} for r in original["references"]
            ]
            body = QuestionBody.model_validate(values)
            return self._insert(
                c,
                user,
                body,
                family=row["family_key"],
                question_key=row["question_key"],
                origin=row["origin"],
                ai_run_id=row["ai_run_id"],
                batch_id=row["external_batch_id"],
                data_scope=row["data_scope"],
            )

        return self._command(
            user, key, "question.clone", {"id": str(identifier), "revision": expected}, run
        )

    def submit(self, user, identifier, expected, key):
        def run(c):
            row = self._question_lock(c, identifier, expected, {"DRAFT", "REVISE"})
            if not c.execute(
                "select id from app_private.question_sources where question_version_id=%s",
                (identifier,),
            ).fetchone():
                raise ContentError("question_sources_required", 422)
            # Revalidate catalog at submission; review cannot restore inactive taxonomy.
            self._taxonomy(
                c,
                QuestionBody.model_validate(
                    {
                        **{k: v for k, v in row.items() if k in QuestionBody.model_fields},
                        "references": [],
                        "authoring_meta": {
                            k: v
                            for k, v in row["authoring_meta"].items()
                            if k in AuthoringMeta.model_fields
                        },
                    }
                ),
            )
            c.execute(
                "update app_private.question_versions set review_status='IN_REVIEW' where id=%s",
                (identifier,),
            )
            return self._question(c, identifier)

        return self._command(
            user, key, "question.submit", {"id": str(identifier), "revision": expected}, run
        )

    def review(self, user, identifier, body: ReviewRequest, key):
        def run(c):
            self._question_lock(c, identifier, body.expected_revision, {"IN_REVIEW"})
            c.execute(
                """insert into app_private.question_reviews
                (question_version_id,reviewer_id,decision,reason,question_revision,rubric)
                values(%s,%s,%s,%s,%s,%s)""",
                (
                    identifier,
                    user,
                    body.decision,
                    body.reason,
                    body.expected_revision,
                    Jsonb(body.rubric.model_dump(mode="json")),
                ),
            )
            return self._question(c, identifier)

        return self._command(
            user,
            key,
            "question.review",
            {"id": str(identifier), "body": body.model_dump(mode="json")},
            run,
            expert=True,
        )

    def retire(self, user, identifier, expected, key):
        def run(c):
            self._question_lock(c, identifier, expected)
            c.execute(
                "update app_private.question_versions set retired_at=clock_timestamp() where id=%s",
                (identifier,),
            )
            return self._question(c, identifier)

        return self._command(
            user, key, "question.retire", {"id": str(identifier), "revision": expected}, run
        )

    def release_practice(self, user, identifier, body, key):
        def run(c):
            row = self._question_lock(c, identifier, body.expected_revision, {"APPROVED"})
            if (
                row["origin"] != "AI"
                or row["data_scope"] != "OPERATIONAL"
                or row["content_hash"] != body.expected_content_hash
            ):
                raise ContentError("practice_release_content_mismatch", 409)
            pins = c.execute(
                "select app_private.practice_source_pins(%s) as pins", (identifier,)
            ).fetchone()["pins"]
            if not pins:
                raise ContentError("practice_release_source_unavailable", 409)
            rubric = body.rubric.model_dump(mode="json") | {
                "type": "PRACTICE_RELEASE_V1",
                "content_hash": row["content_hash"],
                "sources": pins,
            }
            c.execute(
                "insert into app_private.question_reviews(question_version_id,reviewer_id,"
                "decision,reason,question_revision,rubric) "
                "values(%s,%s,'APPROVE',%s,%s,%s)",
                (identifier, user, body.reason, row["revision"], Jsonb(rubric)),
            )
            return self._question(c, identifier)

        return self._command(
            user,
            key,
            "question.release_practice",
            {"id": str(identifier), "body": body.model_dump(mode="json")},
            run,
            expert=True,
        )

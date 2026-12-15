"""Admin/expert index metadata and build admission. No provider calls or secret responses."""

from contextlib import contextmanager
from uuid import UUID

from psycopg.types.json import Jsonb

from app.agents.provider_configuration.crypto import ControlError, sha
from app.core.database import DatabaseUnavailable


class IndexService:
    def __init__(self, database, environment):
        self.db, self.environment = database, environment

    @contextmanager
    def transaction(self, actor, *, read_only=False):
        if self.db is None:
            raise ControlError("index_database_unavailable", 503)
        try:
            with self.db.transaction(actor, read_only=read_only) as c:
                if actor is None:
                    c.execute("select set_config('request.jwt.claim.sub','',true)")
                yield c
        except DatabaseUnavailable as e:
            code = getattr(e.__cause__, "sqlstate", "")
            raise ControlError(
                {
                    "42501": "forbidden",
                    "23514": "index_not_eligible",
                    "23505": "index_conflict",
                    "PT429": "index_quota_exceeded",
                    "PT409": "stale_index_lease",
                }.get(code, "index_database_unavailable"),
                403
                if code == "42501"
                else 429
                if code == "PT429"
                else 409
                if code in ("23514", "23505", "PT409")
                else 503,
            ) from None

    @staticmethod
    def require_admin(c):
        if not c.execute("select app_private.has_app_role('admin') as ok").fetchone()["ok"]:
            raise ControlError("forbidden", 403)

    def authorize_admin(self, actor):
        with self.transaction(actor, read_only=True) as c:
            self.require_admin(c)

    def command(self, c, command, data):
        self.require_admin(c)
        return c.execute(
            "select app_private.rag_catalog(%s,%s) as result",
            (
                command,
                Jsonb({**data, "environment": self.environment}),
            ),
        ).fetchone()["result"]

    def preview(self, actor, body):
        with self.transaction(actor) as c:
            return self.command(c, "PREVIEW", body.model_dump(mode="json"))

    def create(self, actor, body, key: UUID):
        data = body.model_dump(mode="json")
        with self.transaction(actor) as c:
            return self.command(
                c,
                "CREATE",
                data
                | {
                    "idempotency_key": str(key),
                    "request_hash": sha(data),
                },
            )

    def read(self, actor, resource, identity=None, *, limit=25, after=None):
        command = {"indexes": "LIST", "index": "GET", "sources": "SOURCES", "job": "JOB"}[resource]
        with self.transaction(actor, read_only=True) as c:
            result = self.command(
                c,
                command,
                {
                    "id": str(identity) if identity else None,
                    "limit": limit,
                    "after": str(after) if after else None,
                },
            )
            if result is None:
                raise ControlError("index_not_found", 404)
            return result

    def validate(self, actor, identity, acceptance):
        with self.transaction(actor) as c:
            return self.command(
                c, "VALIDATE", acceptance.model_dump(mode="json") | {"id": str(identity)}
            )

    def accept_equivalence(self, actor, identity, expected):
        with self.transaction(actor) as c:
            return self.command(
                c, "ACCEPT_EQUIVALENCE", {"id": str(identity), "expected_sha256": expected}
            )

    def draft(self, actor, body):
        with self.transaction(actor) as c:
            self.require_admin(c)
            return c.execute(
                "select app_private.rag_draft(%s) as result",
                (Jsonb(body.model_dump(mode="json") | {"environment": self.environment}),),
            ).fetchone()["result"]

    def ingest(self, actor, source, build, key, storage):
        from uuid import uuid4

        from app.rag.pipeline import checksum, chunk_text
        from app.rag.storage import ObjectSpec

        sid, mid = uuid4(), uuid4()
        if source.origin_uri is None:
            raise ControlError("managed_ingestion_origin_required", 422)
        data = source.text.encode()
        chunks = chunk_text(data, str(sid), source.chunking, source.content_type)
        if len(chunks) > 128:
            raise ControlError("source_too_many_chunks")
        body = source.model_dump(mode="json")
        body.pop("text")
        request_hash = sha({"source": source.model_dump(mode="json"), "build": build})
        with self.transaction(actor) as c:
            result = c.execute(
                "select app_private.rag_ingest(%s) as result",
                (
                    Jsonb(
                        {
                            "environment": self.environment,
                            "source_id": str(sid),
                            "media_id": str(mid),
                            "source": body,
                            "byte_size": len(data),
                            "checksum": checksum(data),
                            "pending_chunks": [
                                {k: v for k, v in x.items() if k != "text_body"} for x in chunks
                            ],
                            "build": build,
                            "idempotency_key": str(key),
                            "request_hash": request_hash,
                        }
                    ),
                ),
            ).fetchone()["result"]
        spec = ObjectSpec(
            str(actor), result["media_id"], source.content_type, len(data), checksum(data)
        )
        state = self.ingestion_command(actor, "STATE", result["id"])
        if state["upload_verified"] or state["status"] != "QUEUED":
            return result  # immutable receipt replay, no storage side effect
        # Conditional create may fail even for identical bytes; verify by bounded GET.
        # No transaction or lock is held during either storage operation.
        try:
            storage.put(spec, data)
        except Exception:
            pass  # GET, not the provider exception body, decides identity/readiness.
        try:
            existing = storage.get(spec)
            spec.validate(existing, 2000000)
            if existing != data:
                raise ValueError("Conflicting stored bytes")
        except ValueError:
            self.ingestion_command(actor, "UPLOAD_CONFLICT", result["id"])
            raise ControlError("source_upload_conflict", 409) from None
        except Exception:
            raise ControlError("source_upload_unavailable", 503) from None
        self.ingestion_command(
            actor, "VERIFY_UPLOAD", result["id"], checksum=spec.checksum, byte_size=spec.byte_size
        )
        return result

    def ingestion_command(self, actor, command, job_id, **data):
        with self.transaction(actor, read_only=command == "STATE") as c:
            return c.execute(
                "select app_private.rag_ingestion(%s,%s) as result",
                (
                    command,
                    Jsonb({"id": str(job_id), "environment": self.environment, **data}),
                ),
            ).fetchone()["result"]

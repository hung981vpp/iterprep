"""Expert source ingestion and scoped pgvector retrieval. External calls occur outside SQL."""

from uuid import uuid4

from psycopg.types.json import Jsonb
from pydantic import Field, model_validator

from app.agents.contracts import AIPolicy, Strict
from app.assessment.repository import digest, timestamp
from app.rag import quota
from app.rag.pipeline import ChunkPolicy, checksum, chunk_text, pgvector, vector
from app.rag.storage import ObjectSpec


class RAGError(Exception):
    def __init__(self, code, status=409):
        self.code, self.status = code, status
        super().__init__(code)


class SourceInput(Strict):
    title: str = Field(min_length=1, max_length=300)
    origin_uri: str | None
    license_note: str = Field(min_length=1, max_length=2000)
    usage_evidence: str = Field(min_length=1, max_length=2000)
    skill_ids: list[str] = Field(min_length=1, max_length=30)
    framework_ids: list[str] = Field(min_length=1, max_length=30)
    levels: list[str] = Field(min_length=1, max_length=3)
    technologies: list[str] = Field(min_length=1, max_length=10)
    content_type: str
    text: str = Field(min_length=1, max_length=1000000)
    chunking: ChunkPolicy

    @model_validator(mode="after")
    def source_scope(self):
        from urllib.parse import urlsplit
        from uuid import UUID

        if self.origin_uri:
            url = urlsplit(self.origin_uri)
            if url.scheme != "https" or not url.hostname or url.username or url.password:
                raise ValueError("Source URL must be HTTPS without credentials")
        for field in (self.skill_ids, self.framework_ids):
            if len(set(field)) != len(field) or any(str(UUID(x)) != x for x in field):
                raise ValueError("Unique canonical scope IDs required")
        if set(self.levels) - {"INTERN", "FRESHER", "JUNIOR"}:
            raise ValueError("Invalid source level")
        return self


class RAGService:
    def __init__(self, database, provider, storage, *, allow_test=False):
        self.db, self.provider, self.storage, self.allow_test = (
            database,
            provider,
            storage,
            allow_test,
        )

    @staticmethod
    def authorize(c, role="expert"):
        if not c.execute("select app_private.has_app_role(%s) as allowed", (role,)).fetchone()[
            "allowed"
        ]:
            raise RAGError("forbidden", 403)

    def policy(self, c):
        row = c.execute(
            "select id,version,settings from app_private.operation_configs where status='ACTIVE'"
        ).fetchone()
        if row is None:
            raise RAGError("ai_configuration_missing")
        p = AIPolicy.model_validate(row["settings"]["ai_agent"])
        if p.purpose == "TEST" and not self.allow_test:
            raise RAGError("test_configuration")
        registry = c.execute(
            "select * from app_private.embedding_models where id=%s", (p.embedding_id,)
        ).fetchone()
        if (
            not registry
            or registry["model_name"] != p.embedding_model
            or registry["dimensions"] != p.dimensions
            or registry["provider"] != ("fake" if p.purpose == "TEST" else "openai")
        ):
            raise RAGError("embedding_registry_mismatch")
        return p

    def ingest(self, user, body, key):
        data = body.text.encode("utf-8")
        fingerprint = digest(body.model_dump(mode="json"))
        # Prepare metadata/object identity atomically; retry resolves same receipt, no URL fetching.
        with self.db.transaction(user) as c:
            self.authorize(c)
            c.execute(
                "select pg_advisory_xact_lock(hashtextextended(%s,80))", (str(user) + str(key),)
            )
            receipt = c.execute(
                "select * from app_private.request_receipts where user_id=%s and "
                "operation='rag.ingest' and idempotency_key=%s",
                (user, key),
            ).fetchone()
            if receipt:
                if receipt["request_hash"] != fingerprint:
                    raise RAGError("idempotency_conflict")
                sid = str(receipt["resource_id"])
            else:
                sid, mid = str(uuid4()), str(uuid4())
                spec = ObjectSpec(str(user), mid, body.content_type, len(data), checksum(data))
                spec.validate(data, 2000000)
                chunks = chunk_text(data, sid, body.chunking, body.content_type)
                if len(chunks) > 128:
                    raise RAGError("source_too_many_chunks", 422)
                for framework in body.framework_ids:
                    valid = c.execute(
                        "select 1 from app_private.frameworks f where f.id=%s and "
                        "f.status='PUBLISHED' and f.level=any(%s) and f.technology=any(%s)",
                        (framework, body.levels, body.technologies),
                    ).fetchone()
                    if not valid:
                        raise RAGError("source_scope_invalid", 422)
                for skill in body.skill_ids:
                    if not c.execute(
                        "select 1 from app_private.framework_skills where "
                        "skill_id=%s and framework_id=any(%s::uuid[])",
                        (skill, body.framework_ids),
                    ).fetchone():
                        raise RAGError("source_skill_scope_invalid", 422)
                c.execute(
                    "insert into "
                    "app_private.media_objects(id,owner_id,object_key,content_typ"
                    "e,byte_size,checksum,purpose) "
                    "values(%s,%s,%s,%s,%s,%s,'SOURCE')",
                    (mid, user, spec.key, spec.content_type, len(data), spec.checksum),
                )
                meta = {
                    "chunking": body.chunking.model_dump(),
                    "scope": {"framework_ids": body.framework_ids, "levels": body.levels},
                    "usage_evidence": body.usage_evidence,
                }
                # Source creation requires READY media;
                # upload completes before the second transaction.
                c.execute(
                    "insert into "
                    "app_private.request_receipts(user_id,operation,idempotency_k"
                    "ey,request_hash,resource_id,response_meta) "
                    "values(%s,'rag.ingest',%s,%s,%s,%s)",
                    (user, key, fingerprint, sid, Jsonb({"media_id": mid, "meta": meta})),
                )
            if receipt:
                mid = receipt["response_meta"]["media_id"]
                meta = receipt["response_meta"]["meta"]
            policy = self.policy(c)
            source = c.execute(
                "select * from app_private.source_versions where id=%s", (sid,)
            ).fetchone()
            if source and source["status"] in ("READY", "ACTIVE", "RETIRED"):
                return {"id": sid, "status": source["status"]}
            media = c.execute(
                "select * from app_private.media_objects where id=%s", (mid,)
            ).fetchone()
            if not media or str(media["owner_id"]) != str(user):
                raise RAGError("source_owner_invalid")
            spec = ObjectSpec(
                str(user), str(mid), media["content_type"], media["byte_size"], media["checksum"]
            )
            reservation = quota.reserve(c, user, sid, mid, body, self.allow_test)
        with quota.attempt(self.db, user, reservation):
            # No transaction/lock survives an object or embedding call.
            try:
                self.storage.put(spec, data)
            except Exception:
                # An existing conditional object may be an idempotent retry; verify bytes instead.
                if self.storage.get(spec) != data:
                    raise RAGError("storage_conflict") from None
            token = str(reservation["id"])
            with self.db.transaction(user) as c:
                self.authorize(c)
                quota.check(c, reservation)
                c.execute("select pg_advisory_xact_lock(hashtextextended(%s,81))", (sid,))
                source = c.execute(
                    "select * from app_private.source_versions where id=%s for update", (sid,)
                ).fetchone()
                now = c.execute("select clock_timestamp() as now").fetchone()["now"]
                if source and source["status"] in ("READY", "ACTIVE", "RETIRED"):
                    return {"id": sid, "status": source["status"]}
                if (
                    source
                    and source["status"] == "PROCESSING"
                    and timestamp(source["processing_meta"]["lease_until"]) > timestamp(now)
                ):
                    raise RAGError("source_processing")
                meta = meta | {
                    "token": token,
                    "lease_until": timestamp(reservation["lease_until"]).isoformat(),
                    "embedding_id": policy.embedding_id,
                }
                c.execute("update app_private.media_objects set status='READY' where id=%s", (mid,))
                if not source:
                    c.execute(
                        "insert into "
                        "app_private.source_versions(id,version,title,origin_uri,medi"
                        "a_object_id,license_note,checksum,technologies,created_by,st"
                        "atus,processing_meta) "
                        "values(%s,1,%s,%s,%s,%s,%s,%s,%s,'PROCESSING',%s)",
                        (
                            sid,
                            body.title,
                            body.origin_uri,
                            mid,
                            body.license_note,
                            checksum(data),
                            body.technologies,
                            user,
                            Jsonb(meta),
                        ),
                    )
                    for skill in sorted(set(body.skill_ids)):
                        c.execute(
                            "insert into app_private.source_skills values(%s,%s)", (sid, skill)
                        )
                else:
                    c.execute(
                        "update app_private.source_versions set "
                        "status='PROCESSING',processing_meta=%s where id=%s",
                        (Jsonb(meta), sid),
                    )
            try:
                raw = self.storage.get(spec)
                chunks = chunk_text(raw, sid, body.chunking, body.content_type)
                # Commit preflight before paid execution; do not hold locks across the call.
                with self.db.transaction(user) as c:
                    self.authorize(c)
                    quota.check(c, reservation)
                    if self.policy(c) != policy:
                        raise RAGError("embedding_registry_or_policy_changed")
                vectors, usage = self.provider.embed(
                    [x["text_body"] for x in chunks],
                    model=policy.embedding_model,
                    dimensions=policy.dimensions,
                    timeout=policy.timeout_seconds,
                )
                if len(vectors) != len(chunks):
                    raise ValueError("Embedding count mismatch")
                vectors = [vector(x, policy.dimensions) for x in vectors]
                with self.db.transaction(user) as c:
                    self.authorize(c)
                    quota.check(c, reservation)
                    if self.policy(c) != policy:
                        raise RAGError("embedding_registry_or_policy_changed")
                    source = c.execute(
                        "select * from app_private.source_versions where id=%s for update", (sid,)
                    ).fetchone()
                    if (
                        source["status"] != "PROCESSING"
                        or source["processing_meta"].get("token") != token
                    ):
                        raise RAGError("stale_source_lease")
                    for item, embedding in zip(chunks, vectors, strict=True):
                        c.execute(
                            "insert into "
                            "app_private.source_chunks(id,source_version_id,ordinal,text_"
                            "body,locator,text_hash,embedding_model,embedding) "
                            "values(%s,%s,%s,%s,%s,%s,%s,%s::extensions.vector) on "
                            "conflict(source_version_id,ordinal,embedding_model) do "
                            "nothing",
                            (
                                item["id"],
                                sid,
                                item["ordinal"],
                                item["text_body"],
                                item["locator"],
                                item["text_hash"],
                                policy.embedding_id,
                                pgvector(embedding),
                            ),
                        )
                    meta = meta | {
                        "chunk_count": len(chunks),
                        "manifest_hash": digest(chunks),
                        "usage": usage,
                        "validated": True,
                    }
                    c.execute(
                        "update app_private.source_versions set "
                        "status='READY',processing_meta=%s where id=%s",
                        (Jsonb(meta), sid),
                    )
                    quota.finish(c, reservation, usage)
            except Exception:
                with self.db.transaction(user) as c:
                    c.execute(
                        "update app_private.source_versions set status='FAILED' where "
                        "id=%s and status='PROCESSING' and processing_meta->>'token'=%s",
                        (sid, token),
                    )
                raise
            return {"id": sid, "status": "READY"}

    def activate(self, user, sid):
        with self.db.transaction(user) as c:
            self.authorize(c)
            c.execute("select pg_advisory_xact_lock_shared(247,9)")
            c.execute("select pg_advisory_xact_lock(247,8)")
            row = c.execute(
                "select * from app_private.source_versions where id=%s for update", (sid,)
            ).fetchone()
            if row is None:
                raise RAGError("source_not_found", 404)
            if row["processing_meta"].get("private_media_id") and str(row["created_by"]) != str(
                user
            ):
                raise RAGError("forbidden", 403)
            if row["status"] == "ACTIVE":
                return {"id": str(sid), "status": "ACTIVE"}
            if row["status"] != "READY" or not row["processing_meta"].get("validated"):
                raise RAGError("source_not_validated")
            chunks = c.execute(
                "select id,ordinal,text_body,locator,text_hash,embedding_model "
                "from app_private.source_chunks where source_version_id=%s order "
                "by ordinal",
                (sid,),
            ).fetchall()
            meta = row["processing_meta"]
            expected = [
                {
                    k: str(q[k]) if k == "id" else q[k]
                    for k in ("id", "ordinal", "text_body", "locator", "text_hash")
                }
                for q in chunks
            ]
            if (
                len(chunks) != meta["chunk_count"]
                or any(
                    q["embedding_model"] != meta["embedding_id"]
                    or checksum(q["text_body"].encode()) != q["text_hash"]
                    for q in chunks
                )
                or digest(expected) != meta["manifest_hash"]
            ):
                raise RAGError("chunk_manifest_invalid")
            c.execute(
                "update app_private.source_versions set "
                "status='ACTIVE',activated_at=clock_timestamp() where id=%s",
                (sid,),
            )
            return {"id": str(sid), "status": "ACTIVE"}


class Retrieval:
    def __init__(self, database, provider):
        self.db, self.provider = database, provider

    def retrieve(self, user, context, skill, query, policy):
        if skill not in context["skills"] or len(query) > policy.max_input_chars:
            raise RAGError("retrieval_scope_invalid")
        vectors, usage = self.provider.embed(
            [query],
            model=policy.embedding_model,
            dimensions=policy.dimensions,
            timeout=policy.timeout_seconds,
        )
        embedding = vector(vectors[0], policy.dimensions)
        with self.db.transaction(user, read_only=True) as c:
            RAGService.authorize(c, "learner")
            registry = c.execute(
                "select * from app_private.embedding_models where id=%s", (policy.embedding_id,)
            ).fetchone()
            if (
                not registry
                or registry["dimensions"] != policy.dimensions
                or registry["model_name"] != policy.embedding_model
            ):
                raise RAGError("embedding_registry_mismatch")
            rows = c.execute(
                """select c.id as chunk_id,c.source_version_id,c.locator,c.text_hash,c.text_body,
                1-(c.embedding operator(extensions.<=>) %s::extensions.vector) as similarity,
                s.title,s.origin_uri,s.license_note,s.checksum as source_checksum,s.processing_meta,
                c.embedding_model from app_private.source_chunks c
                join app_private.source_versions s on s.id=c.source_version_id
                join app_private.source_skills sk on sk.source_version_id=s.id
                where s.status='ACTIVE' and sk.skill_id=%s and %s=any(s.technologies)
                and c.embedding_model=%s and s.processing_meta->'scope'->'framework_ids' ? %s
                and s.processing_meta->'scope'->'levels' ? %s
                order by c.embedding operator(extensions.<=>) %s::extensions.vector,c.id
                limit %s""",
                (
                    pgvector(embedding),
                    skill,
                    context["technology"],
                    policy.embedding_id,
                    context["framework_id"],
                    context["level"],
                    pgvector(embedding),
                    policy.top_k,
                ),
            ).fetchall()
        result = []
        for row in rows:
            if row["similarity"] < policy.min_similarity:
                continue
            if checksum(row["text_body"].encode()) != row["text_hash"]:
                raise RAGError("retrieval_hash_invalid")
            result.append(
                {
                    k: str(v) if k in ("chunk_id", "source_version_id") else v
                    for k, v in row.items()
                    if k != "processing_meta"
                }
            )
        return result, usage

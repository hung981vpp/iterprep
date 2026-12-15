"""Bounded derived-index worker; all external execution is outside SQL transactions."""

import json
import time
from uuid import UUID

from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import ControlError
from app.agents.provider_transport.contracts import CallBudget
from app.rag.pipeline import ChunkPolicy, chunk_text, pgvector
from app.rag.storage import ObjectSpec

from .resolution import ManagedResolution
from .service import IndexService
from .vectors import canonical_vector


class IndexWorker:
    def __init__(
        self, database, resolver, environment, *, storage=None, allow_live=False, lease_seconds=300
    ):
        if type(lease_seconds) is not int or not 1 <= lease_seconds <= 300:
            raise ValueError("Invalid build lease")
        self.service = IndexService(database, environment)
        self.resolver, self.resolution = resolver, ManagedResolution(resolver)
        self.environment, self.storage, self.allow_live = environment, storage, allow_live
        self.lease_seconds = lease_seconds

    def command(self, c, command, data=None):
        from psycopg.types.json import Jsonb

        return c.execute(
            "select app_private.rag_worker(%s,%s) as result",
            (
                command,
                Jsonb({**(data or {}), "environment": self.environment}),
            ),
        ).fetchone()["result"]

    def maintain(self, batch_size=20):
        with self.service.transaction(None) as c:
            return self.command(c, "MAINTAIN", {"limit": batch_size})

    def owners(self, batch_size=20):
        with self.service.transaction(None) as c:
            return [UUID(v) for v in self.command(c, "OWNERS", {"limit": batch_size})]

    def claim(self, actor):
        with self.service.transaction(actor) as c:
            return self.command(c, "CLAIM", {"lease_seconds": self.lease_seconds})

    @staticmethod
    def identity(job):
        return {"id": str(job["id"]), "lease_token": str(job["lease_token"])}

    def work_once(self, actor):
        if self.resolver.factory.evidence_class == "LIVE_COMPATIBILITY" and not self.allow_live:
            return {"status": "BLOCKED"}
        job = self.claim(actor)
        if job is None:
            return None
        ident = self.identity(job)
        call_id, usage, source_chunks = None, {"usage_known": False}, None
        try:
            with self.service.transaction(actor) as c:
                context = self.command(c, "CONTEXT", ident)
                self.resolution.guards(context)
                self.command(c, "COPY", ident)
            for ordinal in range(job["reserved_units"]):
                with self.service.transaction(actor) as c:
                    read = self.command(c, "READ_BATCH", ident | {"ordinal": ordinal})
                if job["build_request"]["new_source"]:
                    if self.storage is None:
                        raise ControlError("managed_storage_unavailable")
                    m, s = read["media"], read["source"]
                    spec = ObjectSpec(
                        str(m["owner_id"]),
                        str(m["id"]),
                        m["content_type"],
                        m["byte_size"],
                        m["checksum"],
                    )
                    raw = self.storage.get(spec)
                    spec.validate(raw, 2000000)
                    source_chunks = chunk_text(
                        raw,
                        str(s["id"]),
                        ChunkPolicy.model_validate(s["processing_meta"]["chunking"]),
                        m["content_type"],
                    )
                    by_id = {x["id"]: x for x in source_chunks}
                    texts = [by_id[b["id"]]["text_body"] for b in read["batch"]]
                    if any(by_id[b["id"]]["text_hash"] != b["text_hash"] for b in read["batch"]):
                        raise ControlError("ingestion_checksum_mismatch")
                else:
                    texts = read["texts"]
                started = time.monotonic()
                with self.service.transaction(actor) as c:
                    context = self.command(
                        c,
                        "AUTHORIZE",
                        ident
                        | {
                            "ordinal": ordinal,
                            "evidence_class": self.resolver.factory.evidence_class,
                        },
                    )
                    resolved = self.resolution.resolve(context)
                call_id = str(resolved.call_id)
                adapter = self.resolver.factory.create(resolved)
                left = resolved.budget.timeout_seconds - (time.monotonic() - started)
                if left <= 0:
                    raise ProviderError("provider_timeout")
                value = adapter.embed(
                    tuple(texts),
                    budget=CallBudget(
                        ref=resolved.budget.ref,
                        timeout_seconds=left,
                        max_output_tokens=resolved.budget.max_output_tokens,
                    ),
                )
                usage = value.usage
                vectors = []
                for b, text, vector in zip(read["batch"], texts, value.vectors, strict=True):
                    values, fingerprint = canonical_vector(vector, resolved.spec.dimensions)
                    vectors.append(
                        {
                            "chunk_id": b["id"],
                            "text_body": text,
                            "vector": pgvector(values),
                            "vector_sha256": fingerprint,
                        }
                    )
                with self.service.transaction(actor) as c:
                    context = self.command(c, "INSPECT", ident | {"call_id": call_id})
                    self.resolution.resolve(context)
                    self.command(
                        c,
                        "PERSIST",
                        ident | {"call_id": call_id, "vectors": vectors, "usage": usage},
                    )
                call_id = None
            with self.service.transaction(actor) as c:
                context = self.command(c, "CONTEXT", ident)
                self.resolution.guards(context)
                return self.command(
                    c,
                    "COMPLETE",
                    ident
                    | {
                        "source_manifest_canonical": json.dumps(
                            source_chunks,
                            sort_keys=True,
                            ensure_ascii=True,
                            separators=(",", ":"),
                            allow_nan=False,
                        )
                        if source_chunks is not None
                        else None
                    },
                )
        except (ControlError, ProviderError, ValueError, KeyError) as error:
            if isinstance(error, ProviderError):
                usage = error.usage or {"usage_known": False}
            if isinstance(error, ControlError) and error.code in (
                "index_database_unavailable",
                "stale_index_lease",
                "index_conflict",
            ):
                raise
            with self.service.transaction(actor) as c:
                return self.command(c, "ABORT", ident | {"call_id": call_id, "usage": usage})

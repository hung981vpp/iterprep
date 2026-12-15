from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Request

from app.agents.provider import ProviderError
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser
from app.rag.service import RAGError, RAGService, SourceInput

router = APIRouter(tags=["knowledge-sources"])


def service(request: Request) -> RAGService:
    value = request.app.state.rag_service
    if value is None:
        raise HTTPException(
            503, detail={"code": "rag_unavailable"}, headers={"Cache-Control": "no-store"}
        )
    return value


Service = Annotated[RAGService, Depends(service)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]


def call(fn, *args):
    try:
        return fn(*args)
    except RAGError as e:
        raise HTTPException(
            e.status, detail={"code": e.code}, headers={"Cache-Control": "no-store"}
        ) from None
    except ProviderError as error:
        raise HTTPException(
            503, detail={"code": error.code}, headers={"Cache-Control": "no-store"}
        ) from None
    except (DatabaseUnavailable, ValueError):
        raise HTTPException(
            409, detail={"code": "source_processing_failed"}, headers={"Cache-Control": "no-store"}
        ) from None


@router.post("/knowledge/sources", status_code=202)
def ingest(body: SourceInput, user: CurrentUser, rag: Service, idempotency_key: Key) -> dict:
    return call(rag.ingest, user.user_id, body, idempotency_key)


@router.post("/knowledge/sources/{identifier}/activate")
def activate(identifier: UUID, user: CurrentUser, request: Request) -> dict:
    rag = request.app.state.rag_source_activation
    if rag is None:
        raise HTTPException(503, detail={"code": "rag_unavailable"})
    return call(rag.activate, user.user_id, identifier)


@router.post("/knowledge/indexed-sources", status_code=202)
def ingest_indexed(body: dict, user: CurrentUser, request: Request, idempotency_key: Key):
    from app.agents.provider_configuration.crypto import ControlError
    from app.rag.indexes.contracts import IngestionBuild
    from app.rag.indexes.router import parse

    try:
        if set(body) != {"source", "build"}:
            raise ControlError("invalid_index_request", 422)
        source = parse(SourceInput, body["source"])
        build = parse(IngestionBuild, body["build"])
        service = request.app.state.rag_index_ingestion
        storage = request.app.state.rag_index_storage
        if storage is None:
            raise ControlError("source_storage_unavailable", 503)
        return service.ingest(
            user.user_id, source, build.model_dump(mode="json"), idempotency_key, storage
        )
    except ControlError as error:
        raise HTTPException(
            error.status, detail={"code": error.code}, headers={"Cache-Control": "no-store"}
        ) from None

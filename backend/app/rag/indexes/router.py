"""Server-owned index management. No browser provider calls, vectors or private source bodies."""

import json
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, Query, Request

from app.agents.provider_configuration.crypto import ControlError
from app.agents.provider_configuration.router import SensitiveRoute, no_store
from app.identity.dependencies import CurrentUser

from .contracts import Acceptance, BuildRequest, BuildScope, DraftBinding


def admin_access(request: Request, user: CurrentUser):
    request.app.state.rag_index_service.authorize_admin(user.user_id)


router = APIRouter(
    prefix="/admin/ai",
    tags=["Derived embedding indexes"],
    route_class=SensitiveRoute,
    dependencies=[Depends(no_store), Depends(admin_access)],
)
Key = Annotated[UUID, Header(alias="Idempotency-Key")]


def parse(cls, body):
    try:
        return cls.model_validate_json(json.dumps(body))
    except (ValueError, TypeError):
        raise ControlError("invalid_index_request", 422) from None


@router.get("/indexes")
def indexes(
    request: Request,
    user: CurrentUser,
    limit: Annotated[int, Query(ge=1, le=100)] = 25,
    after: UUID | None = None,
):
    return {
        "items": request.app.state.rag_index_service.read(
            user.user_id, "indexes", limit=limit, after=after
        )
    }


@router.get("/indexes/{identity}")
def index(identity: UUID, request: Request, user: CurrentUser):
    return request.app.state.rag_index_service.read(user.user_id, "index", identity)


@router.get("/indexes/{identity}/sources")
def sources(identity: UUID, request: Request, user: CurrentUser):
    return {"items": request.app.state.rag_index_service.read(user.user_id, "sources", identity)}


@router.post("/reindexes/preview")
def preview(body: dict, request: Request, user: CurrentUser):
    result = request.app.state.rag_index_service.preview(user.user_id, parse(BuildScope, body))
    return {k: v for k, v in result.items() if k not in ("plan",)}


@router.post("/reindexes", status_code=202)
def create(body: dict, request: Request, user: CurrentUser, idempotency_key: Key):
    return request.app.state.rag_index_service.create(
        user.user_id, parse(BuildRequest, body), idempotency_key
    )


@router.get("/reindexes/{identity}")
def job(identity: UUID, request: Request, user: CurrentUser):
    return request.app.state.rag_index_service.read(user.user_id, "job", identity)


@router.post("/indexes/{identity}/validate")
def validate(identity: UUID, body: dict, request: Request, user: CurrentUser):
    return request.app.state.rag_index_service.validate(
        user.user_id, identity, parse(Acceptance, body)
    )


@router.post("/index-operation-drafts", status_code=201)
def draft(body: dict, request: Request, user: CurrentUser):
    return request.app.state.rag_index_service.draft(user.user_id, parse(DraftBinding, body))

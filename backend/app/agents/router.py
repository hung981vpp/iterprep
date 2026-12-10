from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Request

from app.agents.contracts import JobDTO, JobRequest
from app.agents.service import AIError, AIService
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser

router = APIRouter(tags=["ai"])


def service(request: Request) -> AIService:
    value = request.app.state.ai_service
    if value is None:
        raise HTTPException(
            503, detail={"code": "ai_unavailable"}, headers={"Cache-Control": "no-store"}
        )
    return value


Service = Annotated[AIService, Depends(service)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]


def call(fn, *args):
    try:
        return fn(*args)
    except AIError as e:
        raise HTTPException(
            e.status, detail={"code": e.code}, headers={"Cache-Control": "no-store"}
        ) from None
    except DatabaseUnavailable:
        raise HTTPException(
            503, detail={"code": "ai_unavailable"}, headers={"Cache-Control": "no-store"}
        ) from None


@router.post("/ai/runs", status_code=202)
def create(body: JobRequest, user: CurrentUser, agent: Service, idempotency_key: Key) -> JobDTO:
    return call(agent.create, user.user_id, body, idempotency_key)


@router.get("/ai/runs/{identifier}")
def get(identifier: UUID, user: CurrentUser, agent: Service) -> JobDTO:
    return call(agent.get, user.user_id, identifier)

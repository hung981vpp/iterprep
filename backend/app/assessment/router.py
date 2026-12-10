from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request

from app.assessment.repository import AssessmentError
from app.assessment.schemas import (
    AnswerRequest,
    Readiness,
    ReassessmentStartRequest,
    Session,
    StartRequest,
)
from app.assessment.service import AssessmentService
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser

router = APIRouter(tags=["assessment"])


def get_service(request: Request) -> AssessmentService:
    if request.app.state.assessment_service is None:
        raise HTTPException(
            503,
            detail={"code": "assessment_unavailable"},
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        )
    return request.app.state.assessment_service


Service = Annotated[AssessmentService, Depends(get_service)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]


def call(function, *args):
    try:
        return function(*args)
    except AssessmentError as error:
        raise HTTPException(
            error.status, detail={"code": error.code}, headers={"Cache-Control": "no-store"}
        ) from None
    except DatabaseUnavailable:
        raise HTTPException(
            503,
            detail={"code": "assessment_unavailable"},
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        ) from None


@router.get("/goals/{goal_id}/assessment-readiness")
def readiness(
    goal_id: UUID,
    user: CurrentUser,
    service: Service,
    mode: Literal["INITIAL", "REASSESS"] = "INITIAL",
    baseline_id: UUID | None = None,
) -> Readiness:
    if mode == "INITIAL" and baseline_id is None:
        return call(service.readiness, user.user_id, goal_id)
    return call(service.readiness, user.user_id, goal_id, mode, baseline_id)


@router.post("/assessments", status_code=201)
def start(
    body: StartRequest | ReassessmentStartRequest,
    user: CurrentUser,
    service: Service,
    idempotency_key: Key,
) -> Session:
    if body.mode == "INITIAL":
        return call(service.start, user.user_id, body.goal_id, idempotency_key)
    return call(
        service.start,
        user.user_id,
        body.goal_id,
        idempotency_key,
        body.mode,
        getattr(body, "baseline_id", None),
    )


@router.get("/assessments/current")
def current(user: CurrentUser, service: Service) -> Session | None:
    return call(service.get, user.user_id)


@router.get("/assessments/{identifier}")
def session(identifier: UUID, user: CurrentUser, service: Service) -> Session:
    return call(service.get, user.user_id, identifier)


@router.get("/assessments/{identifier}/result")
def result(identifier: UUID, user: CurrentUser, service: Service) -> Session:
    value = call(service.get, user.user_id, identifier)
    if value.status != "COMPLETED":
        raise HTTPException(
            409, detail={"code": "assessment_not_completed"}, headers={"Cache-Control": "no-store"}
        )
    return value


@router.post("/assessments/{identifier}/answers")
def answer(
    identifier: UUID, body: AnswerRequest, user: CurrentUser, service: Service, idempotency_key: Key
) -> Session:
    return call(
        service.answer, user.user_id, identifier, body.item_id, body.option_id, idempotency_key
    )


@router.post("/assessments/{identifier}/next")
def next_item(
    identifier: UUID, user: CurrentUser, service: Service, idempotency_key: Key
) -> Session:
    return call(service.next_item, user.user_id, identifier, idempotency_key)


@router.post("/assessments/{identifier}/finish")
def finish(identifier: UUID, user: CurrentUser, service: Service, idempotency_key: Key) -> Session:
    return call(service.finish, user.user_id, identifier, idempotency_key)


@router.post("/assessments/{identifier}/pause")
def pause(identifier: UUID, user: CurrentUser, service: Service, idempotency_key: Key) -> Session:
    return call(service.transition, user.user_id, identifier, "pause", idempotency_key)


@router.post("/assessments/{identifier}/resume")
def resume(identifier: UUID, user: CurrentUser, service: Service, idempotency_key: Key) -> Session:
    return call(service.transition, user.user_id, identifier, "resume", idempotency_key)


@router.post("/assessments/{identifier}/cancel")
def cancel(identifier: UUID, user: CurrentUser, service: Service, idempotency_key: Key) -> Session:
    return call(service.transition, user.user_id, identifier, "cancel", idempotency_key)


@router.get("/assessments/{identifier}/comparison")
def comparison(identifier: UUID, user: CurrentUser, service: Service) -> dict:
    return call(service.comparison, user.user_id, identifier)


@router.get("/goals/{goal_id}/assessments")
def history(
    goal_id: UUID,
    user: CurrentUser,
    service: Service,
    limit: Annotated[int, Query(ge=1, le=100)] = 20,
    cursor: UUID | None = None,
) -> list[dict]:
    return call(service.history, user.user_id, goal_id, limit, cursor)

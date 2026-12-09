from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request

from app.content.repository import CareerError, CareerRepository
from app.content.schemas import (
    CareerRole,
    Framework,
    FrameworkPage,
    Goal,
    GoalCreate,
    GoalPage,
    Technology,
)
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser

router = APIRouter(tags=["career"])


def get_career_repository(request: Request) -> CareerRepository:
    if request.app.state.career_repository is None:
        raise HTTPException(
            503,
            detail={
                "code": "database_unavailable",
                "message": "Career data is temporarily unavailable.",
            },
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        )
    return request.app.state.career_repository


Career = Annotated[CareerRepository, Depends(get_career_repository)]


def call(operation, *args):
    try:
        return operation(*args)
    except CareerError as e:
        raise HTTPException(
            e.status,
            detail={"code": e.code, "message": "Unable to complete career request."},
            headers={"Cache-Control": "no-store"},
        ) from None
    except DatabaseUnavailable:
        raise HTTPException(
            503,
            detail={
                "code": "database_unavailable",
                "message": "Career data is temporarily unavailable.",
            },
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        ) from None


@router.get("/catalog/roles")
def roles(user: CurrentUser, career: Career) -> list[CareerRole]:
    return call(career.roles, user.user_id)


@router.get("/catalog/technologies")
def technologies(user: CurrentUser, career: Career) -> list[Technology]:
    return call(career.technologies, user.user_id)


@router.get("/catalog/frameworks")
def frameworks(
    user: CurrentUser,
    career: Career,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    cursor: UUID | None = None,
    role_id: UUID | None = None,
    level: Literal["INTERN", "FRESHER", "JUNIOR"] | None = None,
    technology: Annotated[str | None, Query(max_length=80)] = None,
) -> FrameworkPage:
    return call(career.frameworks, user.user_id, limit, cursor, role_id, level, technology)


@router.get("/catalog/frameworks/{framework_id}")
def framework(framework_id: UUID, user: CurrentUser, career: Career) -> Framework:
    return call(career.framework, user.user_id, framework_id)


@router.get("/goals")
def goals(
    user: CurrentUser,
    career: Career,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
    cursor: UUID | None = None,
) -> GoalPage:
    return call(career.goals, user.user_id, limit, cursor)


@router.post("/goals")
def select_goal(
    payload: GoalCreate,
    user: CurrentUser,
    career: Career,
    idempotency_key: Annotated[UUID, Header(alias="Idempotency-Key")],
) -> Goal:
    return call(career.select_goal, user.user_id, payload.framework_id, idempotency_key)

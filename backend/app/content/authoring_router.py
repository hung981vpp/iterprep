from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, Response
from pydantic import BaseModel

from app.content.authoring_repository import ContentError, ContentRepository
from app.content.authoring_schemas import (
    Code,
    ExpectedRevision,
    FrameworkCreate,
    FrameworkPage,
    FrameworkRecord,
    FrameworkUpdate,
    Level,
    PublicationCheck,
    PublicationRequest,
    SkillCreate,
    SkillPage,
    SkillRecord,
    SkillUpdate,
    Status,
    TechnologyCreate,
    TechnologyPage,
    TechnologyRecord,
    TechnologyUpdate,
)
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser


def no_store(response: Response):
    response.headers["Cache-Control"] = "no-store"


router = APIRouter(
    prefix="/admin/content", tags=["content authoring"], dependencies=[Depends(no_store)]
)


def get_content_repository(request: Request) -> ContentRepository:
    repository = request.app.state.content_repository
    if repository is None:
        raise unavailable()
    return repository


Content = Annotated[ContentRepository, Depends(get_content_repository)]
Limit = Annotated[int, Query(ge=1, le=100)]
RequestKey = Annotated[UUID, Header(alias="Idempotency-Key")]


def unavailable():
    return HTTPException(
        503,
        detail={
            "code": "database_unavailable",
            "message": "Content data is temporarily unavailable.",
        },
        headers={"Cache-Control": "no-store", "Retry-After": "5"},
    )


def call(operation, *args, **kwargs):
    try:
        return operation(*args, **kwargs)
    except ContentError as error:
        detail = {"code": error.code, "message": "Unable to complete content request."}
        if error.issues is not None:
            detail["issues"] = [issue.model_dump(mode="json") for issue in error.issues]
        raise HTTPException(
            error.status, detail=detail, headers={"Cache-Control": "no-store"}
        ) from None
    except DatabaseUnavailable:
        raise unavailable() from None


class RoleRecord(BaseModel):
    id: UUID
    code: str
    name: str
    is_active: bool


@router.get("/roles")
def roles(user: CurrentUser, content: Content) -> list[RoleRecord]:
    return call(content.roles, user.user_id)


@router.get("/technologies")
def technologies(
    user: CurrentUser,
    content: Content,
    limit: Limit = 50,
    cursor: Code | None = None,
    active: bool | None = None,
) -> TechnologyPage:
    return call(content.technologies, user.user_id, limit, cursor, active)


@router.post("/technologies", status_code=201)
def create_technology(
    payload: TechnologyCreate, user: CurrentUser, content: Content
) -> TechnologyRecord:
    return call(content.create_technology, user.user_id, payload)


@router.patch("/technologies/{code}")
def update_technology(
    code: Code, payload: TechnologyUpdate, user: CurrentUser, content: Content
) -> TechnologyRecord:
    return call(content.update_technology, user.user_id, code, payload)


@router.get("/skills")
def skills(
    user: CurrentUser,
    content: Content,
    limit: Limit = 50,
    cursor: UUID | None = None,
    active: bool | None = None,
) -> SkillPage:
    return call(content.skills, user.user_id, limit, cursor, active)


@router.post("/skills", status_code=201)
def create_skill(payload: SkillCreate, user: CurrentUser, content: Content) -> SkillRecord:
    return call(content.create_skill, user.user_id, payload)


@router.patch("/skills/{skill_id}")
def update_skill(
    skill_id: UUID, payload: SkillUpdate, user: CurrentUser, content: Content
) -> SkillRecord:
    return call(content.update_skill, user.user_id, skill_id, payload)


@router.get("/frameworks")
def frameworks(
    user: CurrentUser,
    content: Content,
    limit: Limit = 50,
    cursor: UUID | None = None,
    status: Status | None = None,
    role_id: UUID | None = None,
    level: Level | None = None,
    technology: Code | None = None,
) -> FrameworkPage:
    return call(content.frameworks, user.user_id, limit, cursor, status, role_id, level, technology)


@router.get("/frameworks/{framework_id}")
def framework(framework_id: UUID, user: CurrentUser, content: Content) -> FrameworkRecord:
    return call(content.framework, user.user_id, framework_id)


@router.post("/frameworks", status_code=201)
def create_framework(
    payload: FrameworkCreate, key: RequestKey, user: CurrentUser, content: Content
) -> FrameworkRecord:
    return call(content.create_framework, user.user_id, payload, key)


@router.put("/frameworks/{framework_id}/skills")
def update_framework(
    framework_id: UUID, payload: FrameworkUpdate, user: CurrentUser, content: Content
) -> FrameworkRecord:
    return call(content.update_framework, user.user_id, framework_id, payload)


@router.delete("/frameworks/{framework_id}", status_code=204)
def delete_framework(
    framework_id: UUID, payload: ExpectedRevision, user: CurrentUser, content: Content
) -> Response:
    call(content.delete_framework, user.user_id, framework_id, payload.expected_revision)
    return Response(status_code=204, headers={"Cache-Control": "no-store"})


@router.post("/frameworks/{framework_id}/clone", status_code=201)
def clone_framework(
    framework_id: UUID,
    payload: ExpectedRevision,
    key: RequestKey,
    user: CurrentUser,
    content: Content,
) -> FrameworkRecord:
    return call(content.create_framework, user.user_id, payload, key, source=framework_id)


@router.get("/frameworks/{framework_id}/publication-check")
def publication_check(framework_id: UUID, user: CurrentUser, content: Content) -> PublicationCheck:
    return call(content.publication_check, user.user_id, framework_id)


@router.post("/frameworks/{framework_id}/publish")
def publish(
    framework_id: UUID, payload: PublicationRequest, user: CurrentUser, content: Content
) -> FrameworkRecord:
    return call(content.publish, user.user_id, framework_id, payload)


@router.post("/frameworks/{framework_id}/retire")
def retire(
    framework_id: UUID, payload: ExpectedRevision, user: CurrentUser, content: Content
) -> FrameworkRecord:
    return call(content.retire, user.user_id, framework_id, payload.expected_revision)

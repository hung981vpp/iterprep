from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, Query, Request

from app.content.authoring_router import call, no_store, unavailable
from app.content.authoring_schemas import Code, Level
from app.identity.dependencies import CurrentUser
from app.questions.repository import QuestionRepository
from app.questions.schemas import (
    PracticeReleaseRequest,
    QuestionCreate,
    QuestionPage,
    QuestionRecord,
    QuestionUpdate,
    ReviewRequest,
    RevisionRequest,
)

router = APIRouter(
    prefix="/admin/questions", tags=["question bank"], dependencies=[Depends(no_store)]
)


def get_questions(request: Request) -> QuestionRepository:
    repository = request.app.state.question_repository
    if repository is None:
        raise unavailable()
    return repository


Questions = Annotated[QuestionRepository, Depends(get_questions)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]
Status = Literal["DRAFT", "IN_REVIEW", "APPROVED", "REJECTED", "REVISE", "RETIRED"]


@router.get("")
def listing(
    user: CurrentUser,
    questions: Questions,
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    cursor: UUID | None = None,
    search: Annotated[str | None, Query(max_length=160)] = None,
    skill_id: UUID | None = None,
    technology: Code | None = None,
    level: Level | None = None,
    status: Status | None = None,
    question_key: UUID | None = None,
) -> QuestionPage:
    return call(
        questions.listing,
        user.user_id,
        limit=limit,
        cursor=cursor,
        search=search,
        skill_id=skill_id,
        technology=technology,
        level=level,
        status=status,
        question_key=question_key,
    )


@router.post("", status_code=201)
def create(
    payload: QuestionCreate, user: CurrentUser, questions: Questions, key: Key
) -> QuestionRecord:
    return call(questions.create, user.user_id, payload, key)


@router.get("/{identifier}")
def detail(identifier: UUID, user: CurrentUser, questions: Questions) -> QuestionRecord:
    return call(questions.get, user.user_id, identifier)


@router.put("/{identifier}")
def update(
    identifier: UUID, payload: QuestionUpdate, user: CurrentUser, questions: Questions, key: Key
) -> QuestionRecord:
    return call(questions.update, user.user_id, identifier, payload, key)


@router.post("/{identifier}/clone", status_code=201)
def clone(
    identifier: UUID, payload: RevisionRequest, user: CurrentUser, questions: Questions, key: Key
) -> QuestionRecord:
    return call(questions.clone, user.user_id, identifier, payload.expected_revision, key)


@router.post("/{identifier}/submit")
def submit(
    identifier: UUID, payload: RevisionRequest, user: CurrentUser, questions: Questions, key: Key
) -> QuestionRecord:
    return call(questions.submit, user.user_id, identifier, payload.expected_revision, key)


@router.post("/{identifier}/reviews")
def review(
    identifier: UUID, payload: ReviewRequest, user: CurrentUser, questions: Questions, key: Key
) -> QuestionRecord:
    return call(questions.review, user.user_id, identifier, payload, key)


@router.post("/{identifier}/retire")
def retire(
    identifier: UUID, payload: RevisionRequest, user: CurrentUser, questions: Questions, key: Key
) -> QuestionRecord:
    return call(questions.retire, user.user_id, identifier, payload.expected_revision, key)


@router.post("/{identifier}/practice-release")
def release_practice(
    identifier: UUID,
    payload: PracticeReleaseRequest,
    user: CurrentUser,
    questions: Questions,
    key: Key,
) -> QuestionRecord:
    return call(questions.release_practice, user.user_id, identifier, payload, key)

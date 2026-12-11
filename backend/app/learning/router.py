from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request

from app.agents.contracts import JobDTO
from app.agents.service import AIError
from app.assessment.repository import AssessmentError
from app.core.database import DatabaseUnavailable
from app.identity.dependencies import CurrentUser
from app.learning.context import ContextError
from app.learning.contracts import (
    CompleteTaskRequest,
    Input,
    MaterializeRequest,
    PlanView,
    PracticeAnswer,
    PracticeRequest,
    PracticeView,
    ReportRequest,
)
from app.learning.service import LearningError, LearningService

router = APIRouter(tags=["learning"])


class EvidenceRequest(Input):
    assessment_id: UUID


class GenerationRequest(Input):
    difficulty: Literal["INTRODUCTORY", "STANDARD", "CHALLENGING"]


def service(request: Request) -> LearningService:
    if request.app.state.learning_service is None:
        raise HTTPException(
            503, detail={"code": "learning_unavailable"}, headers={"Cache-Control": "no-store"}
        )
    return request.app.state.learning_service


Service = Annotated[LearningService, Depends(service)]
Key = Annotated[UUID, Header(alias="Idempotency-Key")]
Limit = Annotated[int, Query(ge=1, le=100)]


def call(fn, *args):
    try:
        return fn(*args)
    except (LearningError, AIError, AssessmentError, ContextError) as error:
        raise HTTPException(
            getattr(error, "status", 409),
            detail={"code": getattr(error, "code", str(error))},
            headers={"Cache-Control": "no-store"},
        ) from None
    except DatabaseUnavailable:
        raise HTTPException(
            503,
            detail={"code": "learning_unavailable"},
            headers={"Cache-Control": "no-store", "Retry-After": "5"},
        ) from None


@router.get("/goals/{goal_id}/learning-readiness")
def readiness(goal_id: UUID, user: CurrentUser, s: Service) -> dict:
    return call(s.readiness, user.user_id, goal_id)


@router.get("/goals/{goal_id}/skill-summary")
def skill_summary(goal_id: UUID, user: CurrentUser, s: Service) -> dict:
    return call(s.skill_summary, user.user_id, goal_id)


@router.post("/goals/{goal_id}/learning-plan-jobs", status_code=202)
def plan_job(
    goal_id: UUID, body: EvidenceRequest, user: CurrentUser, s: Service, key: Key
) -> JobDTO:
    return call(s.request_plan, user.user_id, goal_id, body.assessment_id, key)


@router.post("/plans", status_code=201)
def materialize(body: MaterializeRequest, user: CurrentUser, s: Service, key: Key) -> PlanView:
    return call(s.materialize, user.user_id, body.ai_run_id, key)


@router.get("/goals/{goal_id}/plans")
def history(
    goal_id: UUID, user: CurrentUser, s: Service, limit: Limit = 20, cursor: UUID | None = None
) -> list[dict]:
    return call(s.history, user.user_id, goal_id, limit, cursor)


@router.get("/goals/{goal_id}/active-plan")
def active(goal_id: UUID, user: CurrentUser, s: Service) -> PlanView | None:
    return call(s.active, user.user_id, goal_id)


@router.get("/goals/{goal_id}/learning-progress")
def progress(goal_id: UUID, user: CurrentUser, s: Service) -> dict:
    plan = call(s.active, user.user_id, goal_id)
    return {"active_plan": plan, "ability_updated_by_progress": False}


@router.get("/plans/{identifier}")
def detail(identifier: UUID, user: CurrentUser, s: Service) -> PlanView:
    return call(s.get, user.user_id, identifier)


@router.post("/plans/{identifier}/confirm")
def confirm(identifier: UUID, user: CurrentUser, s: Service, key: Key) -> PlanView:
    return call(s.transition, user.user_id, identifier, "confirm", key)


@router.post("/plans/{identifier}/reject")
def reject(identifier: UUID, user: CurrentUser, s: Service, key: Key) -> PlanView:
    return call(s.transition, user.user_id, identifier, "reject", key)


@router.post("/plans/{identifier}/complete")
def complete(identifier: UUID, user: CurrentUser, s: Service, key: Key) -> PlanView:
    return call(s.transition, user.user_id, identifier, "complete", key)


@router.post("/plans/{identifier}/adjustments", status_code=202)
def adjust(
    identifier: UUID, body: EvidenceRequest, user: CurrentUser, s: Service, key: Key
) -> JobDTO:
    return call(s.request_adjustment, user.user_id, identifier, body.assessment_id, key)


@router.post("/tasks/{identifier}/complete")
def task_complete(
    identifier: UUID,
    user: CurrentUser,
    s: Service,
    key: Key,
    body: CompleteTaskRequest | None = None,
) -> PlanView:
    return call(
        s.complete_task, user.user_id, identifier, key, body.assessment_id if body else None
    )


@router.get("/tasks/{identifier}/practice-readiness")
def practice_readiness(identifier: UUID, user: CurrentUser, s: Service) -> dict:
    return call(s.practice.readiness, user.user_id, identifier)


@router.post("/tasks/{identifier}/practice-generations", status_code=202)
def generate(
    identifier: UUID, body: GenerationRequest, user: CurrentUser, s: Service, key: Key
) -> JobDTO:
    return call(s.request_generation, user.user_id, identifier, body.difficulty, key)


@router.get("/practice-generations/{identifier}")
def generation(identifier: UUID, user: CurrentUser, s: Service) -> dict:
    def read():
        with s.db.transaction(user.user_id, read_only=True) as c:
            s.authorize(c)
            row = c.execute(
                "select app_private.practice_generation_status(%s) as value", (identifier,)
            ).fetchone()["value"]
            if row is None:
                raise LearningError("ai_run_not_found", 404)
            return row

    return call(read)


@router.post("/practice-items", status_code=201)
def issue(body: PracticeRequest, user: CurrentUser, s: Service, key: Key) -> PracticeView:
    return call(s.practice.issue, user.user_id, body.task_id, key)


@router.get("/practice-items/{identifier}")
def practice_detail(identifier: UUID, user: CurrentUser, s: Service) -> PracticeView:
    return call(s.practice.get, user.user_id, identifier)


@router.post("/practice-items/{identifier}/answer")
def practice_answer(
    identifier: UUID, body: PracticeAnswer, user: CurrentUser, s: Service, key: Key
) -> PracticeView:
    return call(s.practice.answer, user.user_id, identifier, body.option_id, key)


@router.post("/practice-items/{identifier}/hint")
def hint(identifier: UUID, user: CurrentUser, s: Service, key: Key) -> dict:
    return call(s.practice.hint, user.user_id, identifier, key)


@router.post("/practice-items/{identifier}/reports", status_code=201)
def report(identifier: UUID, body: ReportRequest, user: CurrentUser, s: Service, key: Key) -> dict:
    return call(s.practice.report, user.user_id, identifier, body.reason, key)


@router.get("/goals/{goal_id}/practice-history")
def practice_history(
    goal_id: UUID, user: CurrentUser, s: Service, limit: Limit = 20, cursor: UUID | None = None
) -> list[dict]:
    return call(s.practice.history, user.user_id, goal_id, limit, cursor)


@router.get("/plans/{identifier}/recovery-readiness")
def recovery_readiness(identifier: UUID, user: CurrentUser, s: Service) -> dict:
    return call(s.recovery_readiness, user.user_id, identifier)


@router.post("/plans/{identifier}/replacements", status_code=202)
def replacement(
    identifier: UUID, body: EvidenceRequest, user: CurrentUser, s: Service, key: Key
) -> JobDTO:
    return call(s.request_replacement, user.user_id, identifier, body.assessment_id, key)

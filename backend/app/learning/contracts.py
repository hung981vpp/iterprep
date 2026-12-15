"""Server-owned task completion policy; AI prose never becomes a numeric threshold."""

from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.agents.contracts import Choice, SourceRef, Strict
from app.learning.context import ContextError


class LearningPolicy(Strict):
    version: Literal["learning-v1"]
    purpose: Literal["TEST", "OPERATIONAL"]
    accepted: bool
    evidence_ref: str = Field(min_length=1)
    practice_min_answers: int = Field(ge=1, le=1000)
    practice_min_accuracy: float = Field(ge=0, le=1)
    require_unassisted: bool
    practice_seconds: int = Field(ge=10, le=86400)
    hint_limit: int = Field(ge=0, le=10)
    family_policy: Literal["UNSEEN_EVER"]

    @model_validator(mode="after")
    def acceptance(self):
        if not self.accepted or not self.evidence_ref.strip():
            raise ValueError("Unaccepted learning policy")
        return self


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)


class MaterializeRequest(Input):
    ai_run_id: UUID


class CompleteTaskRequest(Input):
    assessment_id: UUID | None = None


class PracticeRequest(Input):
    task_id: UUID


class PracticeAnswer(Input):
    option_id: str = Field(min_length=1, max_length=32)


class ReportRequest(Input):
    reason: str = Field(min_length=1, max_length=4000)


def validate_source_pins(c, pins):
    for pin in pins:
        if pin.get("index_id"):
            from psycopg.types.json import Jsonb

            if (
                not pin.get("ai_run_id")
                or not c.execute(
                    "select app_private.rag_pin_valid(%s,%s) as ok",
                    (pin["ai_run_id"], Jsonb(pin)),
                ).fetchone()["ok"]
            ):
                raise ContextError("source_withdrawn")
        row = c.execute(
            "select c.text_hash,c.locator,c.source_version_id from app_private.source_chunks c "
            "join app_private.source_versions s on s.id=c.source_version_id where c.id=%s "
            "and s.status='ACTIVE'",
            (pin["chunk_id"],),
        ).fetchone()
        if (
            not row
            or row["text_hash"] != pin["text_hash"]
            or row["locator"] != pin["locator"]
            or str(row["source_version_id"]) != pin["source_version_id"]
        ):
            raise ContextError("source_withdrawn")


class PracticeCriteria(BaseModel):
    min_answers: int
    min_accuracy: float
    require_unassisted: bool


class TaskProgress(BaseModel):
    answered: int
    qualifying_answers: int
    correct: int
    accuracy: float | None


class TaskView(BaseModel):
    id: UUID
    skill_id: UUID
    position: int
    task_type: Literal["STUDY", "PRACTICE", "REASSESS"]
    title: str
    reason: str
    status: Literal["PENDING", "IN_PROGRESS", "COMPLETED", "SKIPPED"]
    content: str
    completion_criteria: str
    practice_criteria: PracticeCriteria | None
    sources: list[SourceRef]
    carried_from_id: UUID | None
    reassessment_id: UUID | None = None
    progress: TaskProgress


class PlanView(BaseModel):
    id: UUID
    goal_id: UUID
    version: int
    status: Literal["DRAFT", "ACTIVE", "COMPLETED", "SUPERSEDED", "REJECTED"]
    parent_plan_id: UUID | None
    assessment_id: UUID
    ai_run_id: UUID | None
    summary: str
    usable: bool
    unavailable_reason: str | None
    tasks: list[TaskView]


class PracticeQuestion(BaseModel):
    stem: str
    code_snippet: str | None
    options: list[Choice]
    skill_id: UUID


class PracticeFeedback(BaseModel):
    selected_option: str
    is_correct: bool
    correct_option: str
    explanation: str
    sources: list[SourceRef]
    progress: TaskProgress
    ability_updated: Literal[False]


class PracticeView(BaseModel):
    id: UUID
    task_id: UUID
    goal_id: UUID
    status: Literal["ISSUED", "ANSWERED", "VOID"]
    mode: Literal["PRACTICE"]
    origin: Literal["AI", "EXPERT"] | None
    question: PracticeQuestion | None
    hint_count: int
    expires_at: datetime | None
    feedback: PracticeFeedback | None
    evidence_current: bool
    unavailable_reason: str | None

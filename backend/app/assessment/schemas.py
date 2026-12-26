from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class StartRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    goal_id: UUID
    mode: Literal["INITIAL"] = "INITIAL"


class ReassessmentStartRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    goal_id: UUID
    mode: Literal["REASSESS"]
    baseline_id: UUID


class AnswerRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    item_id: UUID
    option_id: str = Field(min_length=1, max_length=32)


class Choice(BaseModel):
    id: str
    text: str


class IssuedQuestion(BaseModel):
    item_id: UUID
    number: int
    stem: str
    code_snippet: str | None
    options: list[Choice]
    skill_id: UUID
    expires_at: datetime


class SkillResult(BaseModel):
    skill_id: UUID
    evidence_count: int
    status: Literal["MET", "BELOW", "INSUFFICIENT"]
    theta_hat: float | None
    posterior_sd: float | None


class ExploratoryObservation(BaseModel):
    skill_id: UUID
    answered: int = Field(ge=0)
    correct: int = Field(ge=0)


class Session(BaseModel):
    id: UUID
    goal_id: UUID
    status: Literal["ACTIVE", "PAUSED", "COMPLETED", "CANCELLED"]
    answered_count: int
    measurement_mode: Literal["CALIBRATED", "EXPLORATORY"]
    current_item: IssuedQuestion | None
    result_available: bool
    expires_at: datetime
    stop_reason: str | None
    accepted_item_id: UUID | None = None
    results: list[SkillResult] = Field(default_factory=list)
    exploratory_summary: list[ExploratoryObservation] = Field(default_factory=list)


class Readiness(BaseModel):
    ready: bool
    code: str
    missing_skills: list[UUID] = Field(default_factory=list)

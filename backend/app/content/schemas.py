from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict


class CareerRole(BaseModel):
    id: UUID
    code: str
    name: str


class Technology(BaseModel):
    code: str
    name: str


class FrameworkSkill(BaseModel):
    id: UUID
    name: str
    weight: float
    target_theta: float | None
    is_required: bool


class Framework(BaseModel):
    id: UUID
    career_role_id: UUID
    role: str
    level: Literal["INTERN", "FRESHER", "JUNIOR"]
    technology: str
    technology_name: str
    version: int
    skills: list[FrameworkSkill]
    measurement_mode: Literal["CALIBRATED", "EXPLORATORY"] = "CALIBRATED"


class FrameworkPage(BaseModel):
    items: list[Framework]
    next_cursor: UUID | None = None


class Goal(BaseModel):
    id: UUID
    framework: Framework
    is_current: bool
    created_at: datetime


class GoalPage(BaseModel):
    items: list[Goal]
    next_cursor: UUID | None = None


class GoalCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    framework_id: UUID

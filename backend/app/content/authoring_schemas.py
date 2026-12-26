import json
from datetime import datetime
from typing import Annotated, Literal, Self
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StrictBool, field_validator, model_validator

from app.content.schemas import Framework

Code = Annotated[str, Field(pattern=r"^[a-z][a-z0-9_]*$", max_length=64)]
Name = Annotated[str, Field(min_length=1, max_length=160)]
Description = Annotated[str, Field(max_length=4000)]
Misconceptions = Annotated[
    list[Annotated[str, Field(min_length=1, max_length=500)]], Field(max_length=50)
]
Revision = Annotated[int, Field(strict=True, ge=1, le=2147483647)]
Level = Literal["INTERN", "FRESHER", "JUNIOR"]
Status = Literal["DRAFT", "PUBLISHED", "RETIRED"]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    @field_validator("*", mode="after")
    @classmethod
    def single_line_names(cls, value, info):
        strings = [value] if isinstance(value, str) else value if isinstance(value, list) else []
        if any(isinstance(item, str) and "\x00" in item for item in strings):
            raise ValueError("Text cannot contain a null character")
        if info.field_name in ("name", "code") and isinstance(value, str):
            if any(ord(c) < 32 or ord(c) == 127 for c in value):
                raise ValueError("Name/code must be a single line")
        return value


class TechnologyCreate(Input):
    code: Code
    name: Name
    description: Description | None = None


class TechnologyUpdate(Input):
    name: Name | None = None
    description: Description | None = None
    is_active: StrictBool | None = None

    @model_validator(mode="after")
    def has_changes(self) -> Self:
        if not self.model_fields_set or any(
            getattr(self, k) is None for k in self.model_fields_set if k != "description"
        ):
            raise ValueError("At least one valid change is required")
        return self


class TechnologyRecord(BaseModel):
    code: str
    name: str
    description: str | None = None
    is_active: bool


class TechnologyPage(BaseModel):
    items: list[TechnologyRecord]
    next_cursor: str | None = None


class SkillCreate(Input):
    code: Code
    name: Name
    description: Description | None = None
    misconceptions: Misconceptions = Field(default_factory=list)


class SkillUpdate(Input):
    name: Name | None = None
    description: Description | None = None
    misconceptions: Misconceptions | None = None
    is_active: StrictBool | None = None

    @model_validator(mode="after")
    def has_changes(self) -> Self:
        if not self.model_fields_set or any(
            getattr(self, k) is None for k in self.model_fields_set if k != "description"
        ):
            raise ValueError("At least one valid change is required")
        return self


class SkillRecord(BaseModel):
    id: UUID
    code: str
    name: str
    description: str | None
    misconceptions: list[str]
    is_active: bool


class SkillPage(BaseModel):
    items: list[SkillRecord]
    next_cursor: UUID | None = None


class SkillTarget(Input):
    skill_id: UUID
    weight: Annotated[float, Field(strict=True, gt=0, allow_inf_nan=False)]
    target_theta: Annotated[float, Field(strict=True, allow_inf_nan=False)] | None = None
    is_required: StrictBool = True


Targets = Annotated[list[SkillTarget], Field(max_length=200)]


class TargetsInput(Input):
    skills: Targets
    review_content: dict | None = None

    @field_validator("review_content")
    @classmethod
    def bounded_review(cls, value):
        if value is not None and len(json.dumps(value, ensure_ascii=False).encode()) > 200000:
            raise ValueError("Framework review content is too large")
        return value

    @field_validator("skills")
    @classmethod
    def unique_skills(cls, skills):
        if len({s.skill_id for s in skills}) != len(skills):
            raise ValueError("Duplicate skills")
        return skills


class FrameworkCreate(TargetsInput):
    career_role_id: UUID
    level: Level
    technology: Code


class FrameworkUpdate(TargetsInput):
    expected_revision: Revision


class ExpectedRevision(Input):
    expected_revision: Revision


class PublicationRequest(ExpectedRevision):
    approval_note: Annotated[str, Field(min_length=1, max_length=2000)]


class DraftFrameworkSkill(BaseModel):
    id: UUID
    name: str
    weight: float
    target_theta: float | None
    is_required: bool


class FrameworkRecord(Framework):
    skills: list[DraftFrameworkSkill]
    review_content: dict = Field(default_factory=dict)
    status: Status
    revision: int
    created_by: UUID
    created_at: datetime
    published_at: datetime | None
    approved_by: UUID | None
    approval_note: str | None


class FrameworkPage(BaseModel):
    items: list[FrameworkRecord]
    next_cursor: UUID | None = None


class PublicationIssue(BaseModel):
    code: str
    message: str
    skill_id: UUID | None = None


class PublicationCheck(BaseModel):
    framework_id: UUID
    revision: int
    ready: bool
    issues: list[PublicationIssue]

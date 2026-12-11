"""Bounded, server-owned contracts; no provider-selected tools or measurement writes."""

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, allow_inf_nan=False)


class AIPolicy(Strict):
    version: Literal["ai-v1"]
    purpose: Literal["OPERATIONAL", "TEST"]
    accepted: bool
    evidence_ref: str = Field(min_length=1)
    generation_model: str = Field(min_length=1)
    embedding_id: str = Field(min_length=1)
    embedding_model: str = Field(min_length=1)
    dimensions: int = Field(ge=1, le=16000)
    prompt_version: Literal["iterprep-grounded-v1"]
    output_version: Literal[1]
    top_k: int = Field(ge=1, le=20)
    min_similarity: float = Field(ge=-1, le=1)
    max_attempts: int = Field(ge=1, le=5)
    max_claims: int = Field(ge=1, le=5)
    timeout_seconds: float = Field(gt=0, le=30)
    deadline_seconds: int = Field(ge=1, le=300)
    lease_seconds: int = Field(ge=1, le=600)
    max_input_chars: int = Field(ge=100, le=100000)
    max_output_tokens: int = Field(ge=100, le=10000)
    reservation_units: float = Field(gt=0)
    quota_window_seconds: int = Field(ge=60, le=2592000)
    user_quota_units: float = Field(gt=0)
    global_quota_units: float = Field(gt=0)
    user_max_jobs: int = Field(ge=1, le=10000)
    global_max_jobs: int = Field(ge=1, le=1000000)

    @model_validator(mode="after")
    def bounds(self):
        if not self.accepted or not self.evidence_ref.strip():
            raise ValueError("Unaccepted AI policy")
        return self


class JobRequest(Strict):
    goal_id: str
    assessment_id: str
    kind: Literal["PLAN", "GENERATE"]
    skill_id: str | None = None
    objective: str = Field(min_length=1, max_length=1000)
    practice_difficulty: Literal["INTRODUCTORY", "STANDARD", "CHALLENGING"]

    @field_validator("goal_id", "assessment_id", "skill_id")
    @classmethod
    def identities(cls, value):
        from uuid import UUID

        if value is not None and str(UUID(value)) != value:
            raise ValueError("Canonical UUID required")
        return value


class ScopedJobRequest(JobRequest):
    """Internal only. HTTP callers cannot supply plan/task scope or ADJUST directly."""

    kind: Literal["PLAN", "GENERATE", "ADJUST"]
    parent_plan_id: str | None = None
    task_id: str | None = None
    replaces_plan_id: str | None = None

    @field_validator("parent_plan_id", "task_id", "replaces_plan_id")
    @classmethod
    def scoped_identities(cls, value):
        return cls.identities(value)


class SourceRef(Strict):
    chunk_id: str
    source_version_id: str
    text_hash: str
    locator: str


class Task(Strict):
    skill_id: str
    task_type: Literal["STUDY", "PRACTICE"]
    title: str = Field(min_length=1, max_length=300)
    content: str = Field(min_length=1, max_length=5000)
    reason: str = Field(min_length=1, max_length=2000)
    completion_criteria: str = Field(min_length=1, max_length=2000)
    source_ids: list[str] = Field(min_length=1, max_length=20)


class PlanDraft(Strict):
    schema_version: Literal[1]
    summary: str = Field(min_length=1, max_length=3000)
    tasks: list[Task] = Field(min_length=1, max_length=30)


class Choice(Strict):
    id: str = Field(pattern=r"^[A-Za-z0-9_-]{1,32}$")
    text: str = Field(min_length=1, max_length=4000)


class QuestionDraft(Strict):
    schema_version: Literal[1]
    skill_id: str
    level: Literal["INTERN", "FRESHER", "JUNIOR"]
    technology: str
    knowledge_objective: str = Field(min_length=1, max_length=1000)
    stem: str = Field(min_length=1, max_length=20000)
    code_snippet: str | None
    options: list[Choice] = Field(min_length=2, max_length=8)
    correct_option: str
    explanation: str = Field(min_length=1, max_length=20000)
    distractor_explanations: dict[str, str]
    distractor_tags: dict[str, str]
    source_ids: list[str] = Field(min_length=1, max_length=20)
    difficulty_hint: Literal["INTRODUCTORY", "STANDARD", "CHALLENGING"]


class JobDTO(Strict):
    id: str
    status: str
    kind: str
    error_code: str | None
    result: dict | None

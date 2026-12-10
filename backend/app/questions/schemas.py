from datetime import datetime
from typing import Annotated, Literal
from urllib.parse import urlsplit
from uuid import UUID

from pydantic import BaseModel, Field, StrictBool, field_validator, model_validator

from app.content.authoring_schemas import Code, Input, Level, Revision

Text = Annotated[str, Field(min_length=1, max_length=20000)]
ReviewStatus = Literal["DRAFT", "IN_REVIEW", "APPROVED", "REJECTED", "REVISE"]


class Option(Input):
    id: Annotated[str, Field(pattern=r"^[A-Za-z0-9_-]{1,32}$")]
    text: Annotated[str, Field(min_length=1, max_length=4000)]


class Reference(Input):
    chunk_id: UUID | None = None
    reference_url: Annotated[str, Field(max_length=2048)] | None = None
    title: Annotated[str, Field(min_length=1, max_length=300)] | None = None
    locator: Annotated[str, Field(max_length=500)] | None = None
    license_note: Annotated[str, Field(min_length=1, max_length=2000)] | None = None
    note: Annotated[str, Field(max_length=2000)] | None = None

    @model_validator(mode="after")
    def reference_shape(self):
        if (self.chunk_id is None) == (self.reference_url is None):
            raise ValueError("Exactly one chunk or bibliographic URL is required")
        if self.reference_url:
            url = urlsplit(self.reference_url)
            if url.scheme != "https" or not url.hostname or url.username or url.password:
                raise ValueError("Reference must be an HTTPS URL without credentials")
            if not self.title or not self.license_note:
                raise ValueError("URL references require a title and usage note")
        return self


class AuthoringMeta(Input):
    knowledge_objective: Annotated[str, Field(max_length=4000)] | None = None
    explanation_distractors: dict[str, Annotated[str, Field(max_length=4000)]] = Field(
        default_factory=dict, max_length=8
    )
    expected_difficulty: Annotated[str, Field(max_length=120)] | None = None
    research_skill_code: Annotated[str, Field(max_length=64)] | None = None
    external_id: Annotated[str, Field(max_length=100)] | None = None


class QuestionBody(Input):
    skill_id: UUID
    level: Level
    technologies: Annotated[list[Code], Field(min_length=1, max_length=10)]
    kind: Literal["SINGLE_CHOICE", "CODE_SINGLE_CHOICE"] = "SINGLE_CHOICE"
    stem: Text
    code_snippet: Annotated[str, Field(max_length=20000)] | None = None
    options: Annotated[list[Option], Field(min_length=2, max_length=8)]
    correct_option: Annotated[str, Field(max_length=32)]
    explanation: Text
    distractor_tags: dict[str, Annotated[str, Field(min_length=1, max_length=500)]] = Field(
        default_factory=dict, max_length=7
    )
    references: Annotated[list[Reference], Field(max_length=30)] = Field(default_factory=list)
    authoring_meta: AuthoringMeta = Field(default_factory=AuthoringMeta)

    @model_validator(mode="after")
    def choices(self):
        ids = [o.id for o in self.options]
        texts = [o.text.casefold().strip() for o in self.options]
        if len(set(ids)) != len(ids) or len(set(texts)) != len(texts):
            raise ValueError("Options must have distinct IDs and text")
        if self.correct_option not in ids:
            raise ValueError("Correct option must exist")
        if set(self.distractor_tags) - (set(ids) - {self.correct_option}):
            raise ValueError("Tags may reference distractors only")
        if set(self.authoring_meta.explanation_distractors) - set(ids):
            raise ValueError("Unknown option in explanations")
        if self.kind == "CODE_SINGLE_CHOICE" and not self.code_snippet:
            raise ValueError("Code question needs a snippet")
        if len(set(self.technologies)) != len(self.technologies):
            raise ValueError("Duplicate technologies")
        refs = [str(r.chunk_id or r.reference_url) for r in self.references]
        if len(refs) != len(set(refs)):
            raise ValueError("Duplicate reference")
        return self

    @field_validator("stem", "explanation", "code_snippet")
    @classmethod
    def no_null(cls, value):
        if value and "\x00" in value:
            raise ValueError("Null character")
        return value


class QuestionCreate(QuestionBody):
    family_key: UUID


class QuestionUpdate(QuestionBody):
    expected_revision: Revision


class RevisionRequest(Input):
    expected_revision: Revision


class ReviewRubric(Input):
    relevance: Annotated[int, Field(strict=True, ge=1, le=4)] | None = None
    clarity: Annotated[int, Field(strict=True, ge=1, le=4)] | None = None
    distractor_quality: Annotated[int, Field(strict=True, ge=1, le=4)] | None = None
    key_confirmed: StrictBool = False
    source_checked: StrictBool = False
    family_checked: StrictBool = False


class ReviewRequest(RevisionRequest):
    decision: Literal["APPROVE", "REJECT", "REVISE"]
    reason: Annotated[str, Field(min_length=1, max_length=4000)]
    rubric: ReviewRubric

    @model_validator(mode="after")
    def approval_checks(self):
        if self.decision == "APPROVE" and not (
            self.rubric.key_confirmed and self.rubric.source_checked and self.rubric.family_checked
        ):
            raise ValueError("Confirm key, references and family before approval")
        return self


class QuestionSummary(BaseModel):
    id: UUID
    question_key: UUID
    family_key: UUID
    version: int
    revision: int
    skill_id: UUID
    skill_code: str
    skill_name: str
    level: Level
    technologies: list[str]
    stem: str
    review_status: ReviewStatus
    validation_status: str
    origin: Literal["EXPERT", "AI"]
    data_scope: Literal["OPERATIONAL", "RESEARCH"]
    retired_at: datetime | None


class AuthoringMetaView(AuthoringMeta):
    validation_scope: Literal["STRUCTURAL_ONLY_SEMANTIC_UNKNOWN"] | None = None


class QuestionRecord(QuestionSummary):
    kind: str
    code_snippet: str | None
    options: list[Option]
    correct_option: str
    explanation: str
    distractor_tags: dict[str, str]
    content_hash: str
    authoring_meta: AuthoringMetaView
    external_batch_id: UUID | None
    created_by: UUID
    created_at: datetime
    references: list[dict]
    reviews: list[dict]
    parameters: list[dict]
    history: list[dict]


class QuestionPage(BaseModel):
    items: list[QuestionSummary]
    next_cursor: UUID | None


class PracticeReleaseRubric(ReviewRubric):
    relevance: Annotated[int, Field(strict=True, ge=1, le=4)]
    clarity: Annotated[int, Field(strict=True, ge=1, le=4)]
    distractor_quality: Annotated[int, Field(strict=True, ge=1, le=4)]
    semantic_correctness_confirmed: StrictBool
    grounding_checked: StrictBool
    distractors_checked: StrictBool

    @model_validator(mode="after")
    def checks(self):
        if not all(
            (
                self.key_confirmed,
                self.source_checked,
                self.family_checked,
                self.semantic_correctness_confirmed,
                self.grounding_checked,
                self.distractors_checked,
            )
        ):
            raise ValueError("All practice quality checks require explicit expert confirmation")
        return self


class PracticeReleaseRequest(RevisionRequest):
    expected_content_hash: str = Field(pattern=r"^[a-f0-9]{64}$")
    reason: str = Field(min_length=1, max_length=4000)
    rubric: PracticeReleaseRubric

"""Explicit, versioned semantic space, corpus and build inputs. No model-name inference."""

from typing import Literal
from uuid import UUID

from pydantic import Field, model_validator

from app.agents.provider_runtime.contracts import RAGIndexRef as IndexRef
from app.agents.provider_transport.contracts import Frozen, VersionRef


class SpaceContract(Frozen):
    version: Literal["semantic-space-v1"]
    upstream_route: str = Field(min_length=1, max_length=200)
    model_revision: str = Field(min_length=1, max_length=200)
    tokenizer_revision: str = Field(min_length=1, max_length=200)
    document_preprocessing: str = Field(min_length=1, max_length=200)
    query_preprocessing: str = Field(min_length=1, max_length=200)
    task_pairing: str = Field(min_length=1, max_length=200)
    dimensions: int = Field(ge=1, le=16000)
    normalization: Literal["NONE", "L2"]
    representation: Literal["VECTOR_FP32_LE_V1"]
    distance: Literal["COSINE"]
    evidence_ref: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")


class BuildScope(Frozen):
    source_ids: tuple[UUID, ...] = Field(min_length=1, max_length=32)
    provider_id: UUID
    check_id: UUID
    budget_id: UUID
    permit_id: UUID
    deadline_seconds: int = Field(ge=1, le=300)
    mode: Literal["COPY_ONLY", "MIXED", "EMBED_ALL"]
    reuse_index_id: UUID | None = None
    equivalence_id: UUID | None = None
    index_key: UUID

    @model_validator(mode="after")
    def scope(self):
        if len(set(self.source_ids)) != len(self.source_ids):
            raise ValueError("Duplicate source")
        if self.mode == "COPY_ONLY" and self.reuse_index_id is None:
            raise ValueError("Copy needs exact origin")
        return self


class BuildRequest(BuildScope):
    expected_corpus_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")


class Equivalence(Frozen):
    id: UUID
    environment: str = Field(pattern=r"^[a-z][a-z0-9_-]{0,31}$")
    source_space_id: str = Field(min_length=1, max_length=200)
    source_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    target_space_id: str = Field(min_length=1, max_length=200)
    target_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    transformation: Literal["IDENTITY"]
    valid_from: int = Field(gt=0)
    valid_until: int = Field(gt=0)
    evidence_ref: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")
    provenance: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")

    @model_validator(mode="after")
    def interval(self):
        if self.valid_until <= self.valid_from or self.source_space_id == self.target_space_id:
            raise ValueError("Invalid equivalence")
        return self


class Acceptance(Frozen):
    quality_evidence_ref: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,199}$")
    retrieval_policy_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    expected_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")


class DraftBinding(Frozen):
    generation_verification: VersionRef | None = None
    embedding_verification: VersionRef | None = None
    source_config_id: UUID
    generation_provider_id: UUID
    generation_check_id: UUID
    generation_permit_id: UUID
    embedding_provider_id: UUID
    embedding_check_id: UUID
    embedding_permit_id: UUID
    execution_budget_id: UUID
    index: IndexRef
    equivalence_id: UUID | None = None


class IngestionBuild(Frozen):
    provider_id: UUID
    check_id: UUID
    budget_id: UUID
    permit_id: UUID
    deadline_seconds: int = Field(ge=1, le=300)
    index_key: UUID
    mode: Literal["EMBED_ALL"]

"""Frozen execution identities; no secrets or environment-selected model defaults."""

from typing import Literal
from uuid import UUID

from pydantic import Field, model_validator

from app.agents.provider_transport.contracts import (
    BudgetPolicyRef,
    Frozen,
    ProviderRef,
    SecurityPolicyRef,
    VersionRef,
)

PROBE_UNIT = "BOUNDED_PROVIDER_PROBE_V1"
PROBE_SUITE = "iterprep-provider-probe-v1"
PROBE_MAX_OUTPUT_TOKENS = 512  # Explicit technical meaning of PROBE_UNIT, not a monetary budget.


class Binding(Frozen):
    provider: ProviderRef
    credential_id: UUID
    security: SecurityPolicyRef
    check_id: UUID
    schema_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")

    @model_validator(mode="after")
    def environment(self):
        if self.provider.environment != self.security.environment:
            raise ValueError("Binding environment mismatch")
        return self


class RAGIndexRef(VersionRef):
    corpus_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    space_id: str = Field(min_length=1)
    space_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")


class ExecutionPins(Frozen):
    version: Literal["provider-execution-v1"]
    operation: VersionRef
    generation: Binding
    embedding: Binding
    embedding_space: VersionRef
    budget: BudgetPolicyRef
    prompt_version: str = Field(min_length=1, max_length=100)
    output_version: int = Field(ge=1)
    context_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    rag_index: RAGIndexRef | None = None
    embedding_equivalence: VersionRef | None = None

    @model_validator(mode="after")
    def environments(self):
        if (
            len(
                {
                    self.operation.environment,
                    self.generation.provider.environment,
                    self.embedding.provider.environment,
                    self.embedding_space.environment,
                    self.budget.environment,
                    *([self.rag_index.environment] if self.rag_index else []),
                    *(
                        [self.embedding_equivalence.environment]
                        if self.embedding_equivalence
                        else []
                    ),
                }
            )
            != 1
        ):
            raise ValueError("Execution environment mismatch")
        return self


class JobLease(Frozen):
    id: UUID
    lease_token: UUID

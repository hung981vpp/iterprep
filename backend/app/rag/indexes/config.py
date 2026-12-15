"""Managed envelope keeps the accepted graph policy and separate immutable bindings."""

import json
from typing import Literal
from uuid import UUID

from app.agents.contracts import AIPolicy
from app.agents.provider_runtime.contracts import RAGIndexRef
from app.agents.provider_transport.contracts import Frozen


class Pair(Frozen):
    generation: UUID
    embedding: UUID


class ManagedConfig(Frozen):
    version: Literal["ai-v2"]
    environment: str
    runtime_status: Literal["A6_REQUIRED"]
    providers: Pair
    checks: Pair
    permits: Pair
    execution_budget_id: UUID
    index: RAGIndexRef
    equivalence_id: UUID | None
    policy: AIPolicy


def graph_policy(raw):
    if raw.get("version") == "ai-v2":
        return ManagedConfig.model_validate_json(json.dumps(raw)).policy
    return AIPolicy.model_validate(raw)

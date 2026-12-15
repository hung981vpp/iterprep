"""Versioned technical compatibility profiles; no private learning/assessment inputs."""

from app.agents.contracts import PlanDraft
from app.agents.provider import ProviderQuestion
from app.agents.provider_configuration.crypto import sha

from .contracts import PROBE_SUITE


def schema_hash(kind, purpose, *, registry_id=None, dimensions=None):
    if purpose == "GENERATION":
        if kind not in ("AUTO_V1", "PLAN", "GENERATE"):
            raise ValueError("Probe purpose mismatch")
        return sha((ProviderQuestion if kind == "GENERATE" else PlanDraft).model_json_schema())
    if purpose != "EMBEDDING" or kind not in ("AUTO_V1", "EMBEDDING_SINGLE", "EMBEDDING_BATCH"):
        raise ValueError("Probe purpose mismatch")
    return sha(
        {
            "contract": PROBE_SUITE,
            "registry_id": registry_id,
            "dimensions": dimensions,
            "count": 2 if kind == "EMBEDDING_BATCH" else 1,
            "representation": "FLOAT32_V1",
        }
    )

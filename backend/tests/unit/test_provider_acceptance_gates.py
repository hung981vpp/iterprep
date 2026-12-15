"""Signed operator acceptance is purpose/scoped, never a synthetic live claim."""

import copy
import json
from uuid import UUID

import pytest
from pydantic import ValidationError

from app.agents.provider_configuration.policies import ProviderAcceptance
from app.agents.provider_runtime.probes import schema_hash


def grant(purpose="GENERATION"):
    return {
        "id": str(UUID(int=1)),
        "provider": {
            "id": str(UUID(int=2)),
            "version": 1,
            "sha256": "a" * 64,
            "environment": "test_gates",
        },
        "credential_id": str(UUID(int=3)),
        "purpose": purpose,
        "data_scope": "TEST",
        "actor_scope": {"kind": "ADMIN_ALLOWLIST_V1", "actor_ids": [str(UUID(int=4))]},
        "checks": {
            kind: str(UUID(int=10 + i))
            for i, kind in enumerate(
                ("PLAN", "GENERATE")
                if purpose == "GENERATION"
                else ("EMBEDDING_SINGLE", "EMBEDDING_BATCH")
            )
        },
        "valid_from": 100,
        "valid_until": 200,
        "authorization_ref": "SYNTHETIC-only",
        "backend_access_approved": True,
        "data_use_approved": True,
        "capability_review_ref": "SYNTHETIC-capability-review",
        (
            "strict_schema_approved" if purpose == "GENERATION" else "embedding_contract_approved"
        ): True,
    }


@pytest.mark.parametrize("purpose", ["GENERATION", "EMBEDDING"])
def test_independent_explicit_capability_approval_required(purpose):
    raw = grant(purpose)
    assert ProviderAcceptance.model_validate_json(json.dumps(raw)).purpose == purpose
    flag = "strict_schema_approved" if purpose == "GENERATION" else "embedding_contract_approved"
    for field in (
        flag,
        "capability_review_ref",
        "authorization_ref",
        "backend_access_approved",
        "data_use_approved",
    ):
        bad = copy.deepcopy(raw)
        bad.pop(field)
        with pytest.raises(ValidationError):
            ProviderAcceptance.model_validate_json(json.dumps(bad))


@pytest.mark.parametrize("change", ["duplicate", "incomplete", "actor", "interval", "scope"])
def test_invalid_acceptance_is_rejected(change):
    raw = grant()
    if change == "duplicate":
        raw["checks"]["GENERATE"] = raw["checks"]["PLAN"]
    elif change == "incomplete":
        raw["checks"].pop("GENERATE")
    elif change == "actor":
        raw["actor_scope"]["kind"] = "SUBJECT_ALLOWLIST_V1"
    elif change == "interval":
        raw["valid_until"] = raw["valid_from"]
    else:
        raw["provider"]["environment"] = "staging"
    with pytest.raises(ValidationError):
        ProviderAcceptance.model_validate_json(json.dumps(raw))


def test_generation_sql_schema_gates_track_the_accepted_wire_contracts():
    from pathlib import Path

    sql = (
        Path(__file__).resolve().parents[3] / "supabase/migrations/"
        "20261215101000_ai_verification_activation.sql"
    ).read_text(encoding="utf-8")
    # Schema changes require an explicit new gate/probe review, never stale evidence reuse.
    assert schema_hash("PLAN", "GENERATION") in sql
    assert schema_hash("GENERATE", "GENERATION") in sql

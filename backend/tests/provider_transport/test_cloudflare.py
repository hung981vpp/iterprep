"""Offline Cloudflare identifiers and wire contracts, never provider evidence."""

from uuid import UUID

import pytest
from pydantic import SecretStr, ValidationError

from app.agents.provider_configuration.contracts import ProviderDraft
from app.agents.provider_configuration.policies import ActorScope, Permit
from app.agents.provider_transport.adapters import OpenAIEmbeddingsAdapter
from app.agents.provider_transport.contracts import SecurityPolicyRef
from app.agents.provider_transport.urls import canonical_url

from .fixtures import RecordingTransport, budget, credentials, limits, ref, spec

BASE_URL = "https://api.cloudflare.com/client/v4/accounts/" + "0" * 32 + "/ai/v1"


def candidate(model):
    return spec(
        "OPENAI_EMBEDDINGS_V1",
        base_url=BASE_URL,
        model=model,
        dimensions=1024,
        dimensions_mode="NATIVE",
    )


def draft(model):
    return ProviderDraft(
        data_scope="TEST",
        provider_key=UUID(int=1),
        purpose="EMBEDDING",
        base_url=BASE_URL,
        adapter="OPENAI_EMBEDDINGS_V1",
        profile="STANDARD_V1",
        bearer_mode="REQUIRED",
        model=model,
        credential={"mode": "replace", "bearer": SecretStr("SYNTHETIC-only")},
        security_policy_ref=ref(SecurityPolicyRef, 2),
        limits=limits(),
        embedding_space_id="synthetic-cf-bge-m3-v1",
        dimensions=1024,
        dimensions_mode="NATIVE",
        reason="Synthetic identifier test",
    )


def permit(model):
    return Permit(
        id=UUID(int=6),
        provider_id=UUID(int=1),
        candidate_sha256="a" * 64,
        environment="test",
        model=model,
        actor_scope=ActorScope(kind="ADMIN_ALLOWLIST_V1", actor_ids=(UUID(int=7),)),
        evidence_class="LIVE_COMPATIBILITY",
        valid_from=1,
        expires_at=100,
        max_calls=2,
        max_units=256,
        unit_definition_id="input_tokens_v1",
        purpose="EMBEDDING",
        authorization_ref="SYNTHETIC-offline-test-only",
        backend_access_approved=True,
        data_use_approved=True,
    )


@pytest.mark.parametrize("contract", [candidate, draft, permit])
@pytest.mark.parametrize(
    "model",
    ["@cf/baai/bge-m3", "cx/gpt-5.6-luna", "cx/gpt-5.6-luna(max)", "SYNTHETIC-model", "a" * 200],
)
def test_model_ids_preserved_across_draft_permit_and_runtime(contract, model):
    assert contract(model).model == model


@pytest.mark.parametrize("contract", [candidate, draft, permit])
@pytest.mark.parametrize(
    "model",
    [
        "@other/baai/bge-m3",
        "@cf/",
        "@cf//bge-m3",
        "@cf/baai/",
        "@CF/baai/bge-m3",
        "@cf/baai/bge-m3?query",
        "@cf/baai/bge-m3\r\nAuthorization: injected",
        " @cf/baai/bge-m3",
        "@cf/baai/bge-m3@host",
        "@cf/baai/bge-m3/extra",
        "@cf/baai/" + "a" * 192,
        "a" * 201,
        "cx/gpt-5.6-luna(max)\n",
        "cx/model name",
        "cx/model?api_key=hidden",
    ],
)
def test_model_ids_reject_other_namespaces_controls_and_overlong_values(contract, model):
    with pytest.raises(ValidationError):
        contract(model)


@pytest.mark.parametrize("count", [1, 2])
def test_bge_m3_native_wire_uses_existing_adapter_without_extra_request(count):
    s = candidate("@cf/baai/bge-m3")
    s_limits = limits(max_response_bytes=200000)
    vectors = [[0.125] * 1024 for _ in range(count)]
    t = RecordingTransport(
        {
            "data": [{"index": i, "embedding": row} for i, row in enumerate(vectors)],
            "usage": {"total_tokens": count * 4},
        },
        s,
    )
    t.policy = t.policy.model_copy(update={"limits": s_limits})
    texts = tuple(f"SYNTHETIC fixture {i}" for i in range(count))
    result = OpenAIEmbeddingsAdapter(s, credentials(s), t).embed(texts, budget=budget())
    assert canonical_url(BASE_URL) == BASE_URL
    assert len(t.calls) == 1
    assert t.calls[0][:2] == (
        "embeddings",
        {"model": "@cf/baai/bge-m3", "input": list(texts), "encoding_format": "float"},
    )
    assert result.vectors == tuple(tuple(row) for row in vectors)
    assert result.usage == {"usage_known": True, "embedding_tokens": count * 4}

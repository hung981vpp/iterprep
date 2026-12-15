"""Pure canonical representation and graph composition; no live/provider activation."""

import hashlib
import struct
from uuid import uuid4

import pytest

from app.rag.indexes.config import ManagedConfig, graph_policy
from app.rag.indexes.vectors import canonical_vector


@pytest.mark.parametrize(
    "values",
    [
        [float("nan"), 1, 2],
        [float("inf"), 1, 2],
        [1e100, 1, 2],
        [1e-100, 0, 0],
        [0, 0, 0],
        [True, 1, 2],
        ["1", 2, 3],
        [1, 2],
    ],
)
def test_reject_invalid_stored_representation(values):
    with pytest.raises(ValueError):
        canonical_vector(values, 3)


def test_hash_is_exact_float32_little_endian_with_dimension_prefix():
    vector, actual = canonical_vector([1.00000001, -0.0, 1e-45], 3)
    expected = hashlib.sha256(struct.pack("<Ifff", 3, 1.00000001, -0.0, 1e-45)).hexdigest()
    assert actual == expected and vector[0] == 1.0 and vector[-1] > 0
    assert canonical_vector([1.0, 0.0, 1e-45], 3)[1] != actual


def test_managed_envelope_preserves_graph_policy_without_defaults():
    import sys
    from pathlib import Path

    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "integration"))
    from ai_fixture import policy

    ref = {
        "id": str(uuid4()),
        "version": 1,
        "sha256": "a" * 64,
        "environment": "synthetic",
        "corpus_sha256": "b" * 64,
        "space_id": "synthetic",
        "space_sha256": "c" * 64,
    }
    raw = {
        "version": "ai-v2",
        "environment": "synthetic",
        "runtime_status": "A6_REQUIRED",
        "providers": {"generation": str(uuid4()), "embedding": str(uuid4())},
        "checks": {"generation": str(uuid4()), "embedding": str(uuid4())},
        "permits": {"generation": str(uuid4()), "embedding": str(uuid4())},
        "execution_budget_id": str(uuid4()),
        "index": ref,
        "equivalence_id": None,
        "policy": policy().model_dump(mode="json"),
    }
    parsed = ManagedConfig.model_validate_json(__import__("json").dumps(raw))
    assert graph_policy(raw) == parsed.policy
    for field in ("index", "checks", "permits", "policy"):
        bad = dict(raw)
        bad.pop(field)
        with pytest.raises(ValueError):
            graph_policy(bad)


def test_managed_graph_uses_pinned_independent_ports_and_exact_derived_citations():
    # Pure synthetic composition, not an ACTIVE database config or live verification.
    import json
    from contextlib import contextmanager
    from types import SimpleNamespace

    from ai_fixture import policy

    from app.agents.graph import AgentGraph
    from app.agents.provider import Generated
    from app.agents.provider_runtime.contracts import ExecutionPins
    from app.agents.provider_runtime.facade import PinnedProviderFacade
    from app.agents.provider_transport.contracts import CallBudget, Embedded
    from app.rag.indexes.runtime import DerivedRetrieval

    ref = {"id": str(uuid4()), "version": 1, "sha256": "a" * 64, "environment": "synthetic"}
    bind = {
        "provider": ref,
        "credential_id": str(uuid4()),
        "security": ref,
        "check_id": str(uuid4()),
        "schema_sha256": "b" * 64,
    }
    index = {
        **ref,
        "id": str(uuid4()),
        "corpus_sha256": "c" * 64,
        "space_id": "SYNTHETIC",
        "space_sha256": "d" * 64,
    }
    raw = {
        "version": "provider-execution-v1",
        "operation": ref,
        "generation": bind,
        "embedding": {**bind, "provider": {**ref, "id": str(uuid4())}},
        "embedding_space": ref,
        "budget": ref,
        "prompt_version": "iterprep-grounded-v1",
        "output_version": 1,
        "context_sha256": "e" * 64,
        "rag_index": index,
    }
    pins = ExecutionPins.model_validate_json(json.dumps(raw))
    skill = str(uuid4())
    chunk = str(uuid4())
    source = str(uuid4())
    context = {
        "framework_id": str(uuid4()),
        "framework_version": 1,
        "level": "FRESHER",
        "technology": "python",
        "skills": {skill: {"name": "SYNTHETIC skill"}},
        "prerequisites": [],
        "skill_order": [skill],
        "learning_progress": {},
    }
    text = "SYNTHETIC reference"
    from app.rag.pipeline import checksum

    citation = {
        "chunk_id": chunk,
        "source_version_id": source,
        "text_hash": checksum(text.encode()),
        "locator": "synthetic:0",
        "source_checksum": "f" * 64,
        "text_body": text,
        "skill_id": skill,
        "similarity": 1.0,
        "title": "SYNTHETIC",
        "origin_uri": "https://example.invalid",
        "license_note": "SYNTHETIC",
        "index_id": str(pins.rag_index.id),
        "index_sha256": pins.rag_index.sha256,
        "index_space_sha256": pins.rag_index.space_sha256,
        "vector_sha256": "a" * 64,
    }
    events = []

    class Admission:
        def authorize(self, actor, lease, provided, purpose):
            assert provided == pins and provided.rag_index == pins.rag_index
            events.append(purpose)
            binding = provided.generation if purpose == "GENERATION" else provided.embedding
            return SimpleNamespace(
                spec=SimpleNamespace(
                    ref=binding.provider,
                    security_ref=binding.security,
                    credential_id=binding.credential_id,
                    purpose=purpose,
                    model=purpose + "-SYNTHETIC",
                    dimensions=3,
                    embedding_space=pins.embedding_space,
                ),
                budget=CallBudget(ref=pins.budget, timeout_seconds=5.0, max_output_tokens=500),
            )

        def complete(self, *args, **result):
            assert result["succeeded"]

    class Factory:
        def create(self, resolved):
            class Port:
                def embed(self, texts, *, budget):
                    return Embedded(((1.0, 0.0, 0.25),), {"embedding_tokens": 1})

                def generate(self, payload, *, kind, budget):
                    assert payload["untrusted_knowledge"][0]["chunk_id"] == chunk
                    assert "index_id" not in payload["untrusted_knowledge"][0]
                    return Generated(
                        {
                            "schema_version": 1,
                            "summary": "SYNTHETIC",
                            "tasks": [
                                {
                                    "skill_id": skill,
                                    "task_type": "STUDY",
                                    "title": "Synthetic task",
                                    "content": "Synthetic content",
                                    "reason": "Synthetic gap",
                                    "completion_criteria": "Read",
                                    "source_ids": [chunk],
                                }
                            ],
                        },
                        {"input_tokens": 1, "output_tokens": 1},
                    )

            return Port()

    claimed = {
        "id": str(uuid4()),
        "lease_token": str(uuid4()),
        "provider_execution_pins": pins.model_dump(mode="json"),
    }
    facade = PinnedProviderFacade(uuid4(), claimed, pins, Admission(), Factory())

    class Connection:
        def execute(self, sql, params):
            if "rag_retrieve" in sql:
                assert str(params[0]) == claimed["id"]
                return SimpleNamespace(fetchone=lambda: {"result": [citation]})
            return SimpleNamespace(fetchone=lambda: claimed)

    class DB:
        @contextmanager
        def transaction(self, *args, **kwargs):
            yield Connection()

    ai = SimpleNamespace(
        db=DB(), check_lease=lambda *args: None, validate_pinned=lambda *args: None
    )
    retrieval = DerivedRetrieval(ai, claimed, facade)
    p = policy(generation_model="GENERATION-SYNTHETIC", embedding_model="EMBEDDING-SYNTHETIC")
    request = {
        "kind": "PLAN",
        "skill_id": None,
        "objective": "SYNTHETIC objective",
        "practice_difficulty": "STANDARD",
    }
    result = AgentGraph(facade, retrieval, p).run(uuid4(), context, request, 10)
    assert result["status"] == "SUCCEEDED" and events == ["EMBEDDING", "GENERATION"]
    assert result["sources"][0]["index_id"] == index["id"]
    assert result["sources"][0]["chunk_id"] == chunk

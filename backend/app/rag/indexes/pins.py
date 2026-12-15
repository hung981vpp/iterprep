"""Exact nonsecret runtime snapshots; no latest resolution or live promotion."""

import json

from app.agents.provider_runtime.contracts import ExecutionPins
from app.agents.provider_runtime.resolver import reference


def execution_pins(scope, policy, context_hash):
    proof = scope["equivalence"]
    return ExecutionPins.model_validate_json(
        json.dumps(
            {
                "version": "provider-execution-v1",
                "operation": scope["operation"],
                "generation": scope["generation_binding"],
                "embedding": scope["embedding_binding"],
                "embedding_space": scope["space_ref"],
                "budget": reference(scope["budget"]),
                "prompt_version": policy.prompt_version,
                "output_version": policy.output_version,
                "context_sha256": context_hash,
                "rag_index": {
                    "id": scope["index"]["id"],
                    "version": scope["index"]["version"],
                    "sha256": scope["index"]["sha256"],
                    "environment": scope["index"]["environment"],
                    "corpus_sha256": scope["index"]["corpus_sha256"],
                    "space_id": scope["index"]["embedding_space_id"],
                    "space_sha256": scope["index"]["space_sha256"],
                },
                "embedding_equivalence": reference(proof) if proof and proof.get("id") else None,
            },
            default=str,
        )
    )

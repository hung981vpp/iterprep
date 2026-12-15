"""Offline A6 preparation only. This module cannot authorize, promote or execute calls."""

import hashlib
import json
import re
from pathlib import Path

from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import canonical, sha
from app.agents.provider_runtime.contracts import PROBE_SUITE
from app.agents.provider_runtime.probes import schema_hash
from app.agents.provider_runtime.worker import PROBE_INPUT, PROBE_TEXTS
from app.agents.provider_transport.contracts import ProviderSpec

GENERATION_CANDIDATE = {
    "base_url": "https://api.xingchiapi.com/v1",
    "model": "gpt-6-luna",
    "adapter": "OPENAI_RESPONSES_V1",
    "profile": "XINGCHI_RESPONSES_V1",
    "status": "CANDIDATE_NOT_VERIFIED",
    "authentication": "OWNER_AND_PROVIDER_DECISION_REQUIRED",
}


def preparation(
    embedding: ProviderSpec | None = None, embedding_registry_id: str | None = None
) -> dict:
    """Generate requirements from real probe schemas, not a capability attestation.

    An optional embedding spec is an independently proposed, nonsecret revision. It
    supplies the exact registry/dimension identity for schema hashing only. No DB,
    policy trust store, credentials, environment or network is accessed here.
    """
    if embedding is not None and embedding.purpose != "EMBEDDING":
        raise ValueError("Independent embedding specification required")
    if (embedding is None) != (embedding_registry_id is None) or (
        embedding_registry_id is not None
        and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,199}", embedding_registry_id)
    ):
        raise ValueError("Exact embedding registry ID required with specification")
    probes = []
    for kind in ("PLAN", "GENERATE", "EMBEDDING_SINGLE", "EMBEDDING_BATCH"):
        purpose = "EMBEDDING" if kind.startswith("EMBEDDING") else "GENERATION"
        configured = purpose == "GENERATION" or embedding is not None
        digest = None
        if configured:
            digest = schema_hash(
                kind,
                purpose,
                registry_id=embedding_registry_id,
                dimensions=embedding.dimensions if embedding else None,
            )
        probes.append(
            {
                "probe_kind": kind,
                "purpose": purpose,
                "suite": PROBE_SUITE,
                "schema_sha256": digest,
                "schema_identity": "PROPOSED_NOT_DB_VERIFIED"
                if configured
                else "EXACT_JOB_REGISTRY_REQUIRED",
                "status": "NOT_RUN",
                "evidence_class": "NO_EXECUTION_EVIDENCE",
                "admission_path": "/v1/admin/ai/provider-versions/{identity}/tests",
                "maximum_calls_per_admitted_probe": 1,
                "input_sha256": sha(PROBE_INPUT)
                if purpose == "GENERATION"
                else sha(PROBE_TEXTS[: 2 if kind.endswith("BATCH") else 1]),
                "unit_definition_id": "BOUNDED_PROVIDER_PROBE_V1",
                "maximum_output_tokens": 512 if purpose == "GENERATION" else None,
                "embedding_text_count": (2 if kind.endswith("BATCH") else 1)
                if purpose == "EMBEDDING"
                else None,
            }
        )
    return {
        "schema_version": 1,
        "label": "A6_OFFLINE_PREPARATION_NOT_AUTHORIZATION",
        "external_calls": 0,
        "ready_for_live_execution": False,
        "ready_for_activation": False,
        "generation_candidate": GENERATION_CANDIDATE.copy(),
        "embedding_candidate_ref": embedding.ref.model_dump(mode="json") if embedding else None,
        "embedding_registry_id": embedding_registry_id,
        "registry_binding_status": "NOT_DB_VERIFIED",
        "embedding_decision": "EXPLICIT_PROPOSAL_ONLY" if embedding else "UNDECIDED",
        "probes": probes,
        "additional_gates": [
            {"id": "BACKEND_ACCESS_AND_DATA_USE", "status": "OWNER_PROVIDER_APPROVAL_REQUIRED"},
            {"id": "EXACT_CREDENTIAL_AND_SPEND", "status": "OWNER_APPROVAL_REQUIRED"},
            {"id": "SIGNED_CURRENT_POLICIES_AND_CUMULATIVE_PERMIT", "status": "NOT_CHECKED"},
            {
                "id": "ADJUST_SCHEMA_AND_STRICT_SCHEMA_ENFORCEMENT",
                "status": "MANUAL_REVIEW_REQUIRED",
            },
            {
                "id": "PROVIDER_VERIFICATION_COMMAND",
                "status": "SCOPED_GUARDS_REQUIRE_EXACT_EVIDENCE",
            },
            {
                "id": "ACTIVE_AI_V2_POSITIVE_INTEGRATION",
                "status": "OPERATIONAL_LIVE_EVIDENCE_REQUIRED",
            },
            {"id": "SEMANTIC_QUALITY", "status": "NOT_RUN_SEPARATE_EVALUATION"},
        ],
        "report_allowlist": [
            "job_id",
            "call_id",
            "provider_revision_ref",
            "credential_id",
            "security_policy_refs",
            "budget_policy_refs",
            "permit_id",
            "schema_sha256",
            "evidence_class",
            "result_code",
            "usage_known",
            "bounded_numeric_usage",
            "provider_request_id",
            "internal_correlation_id",
            "started_at",
            "finished_at",
        ],
    }


def write_preparation(directory: Path, report: dict) -> str:
    """Exclusive fresh directory and exact UTF-8/LF bytes; never overwrite evidence."""
    data = canonical(report) + b"\n"
    digest = hashlib.sha256(data).hexdigest()
    manifest = (
        canonical(
            {
                "label": "A6_OFFLINE_PREPARATION",
                "files": [{"path": "requirements.json", "bytes": len(data), "sha256": digest}],
            }
        )
        + b"\n"
    )
    directory.mkdir(parents=True, exist_ok=False)
    (directory / "requirements.json").write_bytes(data)
    (directory / "manifest.json").write_bytes(manifest)
    if hashlib.sha256((directory / "requirements.json").read_bytes()).hexdigest() != digest:
        raise ValueError("Preparation artifact integrity failure")
    return digest


def read_embedding(path: Path) -> ProviderSpec:
    if path.stat().st_size > 32768:
        raise ValueError("Embedding specification too large")
    raw = path.read_bytes()
    if len(raw) > 32768:
        raise ValueError("Embedding specification too large")
    # Strict extra-forbid contract rejects credential values/header maps. Never echo
    # validation input, even when the input file was accidentally secret-bearing.
    return ProviderSpec.model_validate_json(raw)


def main(argv=None) -> int:
    import argparse

    parser = argparse.ArgumentParser(description="Offline A6 requirements; no live execution")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--embedding-spec", type=Path)
    parser.add_argument("--embedding-registry-id")
    args = parser.parse_args(argv)
    try:
        embedding = read_embedding(args.embedding_spec) if args.embedding_spec else None
        digest = write_preparation(args.output, preparation(embedding, args.embedding_registry_id))
    except (ValueError, OSError, ProviderError):
        print(json.dumps({"status": "PREPARATION_FAILED", "external_calls": 0}))
        return 1
    print(json.dumps({"status": "PREPARED_NOT_AUTHORIZED", "sha256": digest, "external_calls": 0}))
    return 0

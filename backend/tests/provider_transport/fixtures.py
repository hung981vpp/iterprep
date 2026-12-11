"""SYNTHETIC transport fixtures; no real endpoint, key, learner or bank."""

import json
from dataclasses import replace
from uuid import UUID

from pydantic import SecretStr

from app.agents.provider_transport.contracts import (
    BudgetPolicyRef,
    CallBudget,
    Credentials,
    Limits,
    ProviderRef,
    ProviderSpec,
    SecurityPolicy,
    SecurityPolicyRef,
    TransportResponse,
    VersionRef,
)


def ref(cls=ProviderRef, number=1):
    return cls(id=UUID(int=number), version=1, sha256="a" * 64, environment="test")


def limits(**overrides):
    return Limits(
        **{
            "connect_seconds": 1.0,
            "read_seconds": 1.0,
            "write_seconds": 1.0,
            "pool_seconds": 0.1,
            "dns_seconds": 0.2,
            "max_request_bytes": 100000,
            "max_response_bytes": 100000,
            "max_header_bytes": 4096,
            "max_json_depth": 32,
            "max_json_items": 10000,
            "max_concurrency": 2,
            "max_dns_addresses": 16,
            "max_embedding_batch": 8,
            **overrides,
        }
    )


def budget(**overrides):
    return CallBudget(
        **{
            "ref": ref(BudgetPolicyRef, 3),
            "timeout_seconds": 2.0,
            "max_output_tokens": 300,
            **overrides,
        }
    )


def spec(adapter="OPENAI_RESPONSES_V1", **overrides):
    extra = {}
    if adapter == "OPENAI_CHAT_COMPLETIONS_V1":
        extra["chat_token_parameter"] = "max_completion_tokens"
    if adapter == "OPENAI_EMBEDDINGS_V1":
        extra.update(
            purpose="EMBEDDING",
            dimensions=3,
            dimensions_mode="EXPLICIT",
            embedding_space=ref(VersionRef, 5),
        )
    return ProviderSpec(
        **{
            "ref": ref(),
            "security_ref": ref(SecurityPolicyRef, 2),
            "credential_id": UUID(int=4),
            "purpose": "GENERATION",
            "adapter": adapter,
            "profile": "STANDARD_V1",
            "bearer_mode": "REQUIRED",
            "base_url": "https://provider.example/v1",
            "model": "SYNTHETIC-model",
            **extra,
            **overrides,
        }
    )


def credentials(s, **overrides):
    return replace(
        Credentials(
            s.credential_id, s.ref, s.purpose, s.base_url, SecretStr("SYNTHETIC-canary-token")
        ),
        **overrides,
    )


def policy(s=None, **overrides):
    s = s or spec()
    return SecurityPolicy(
        ref=s.security_ref,
        allowed_base_urls=(s.base_url,),
        limits=limits(**overrides),
        denied_networks=(),
    )


def plan():
    return {
        "schema_version": 1,
        "summary": "SYNTHETIC plan",
        "tasks": [
            {
                "skill_id": "synthetic-skill",
                "task_type": "STUDY",
                "title": "Read",
                "content": "SYNTHETIC content",
                "reason": "Fixture",
                "completion_criteria": "Read",
                "source_ids": ["synthetic-chunk"],
            }
        ],
    }


def question():
    return {
        "schema_version": 1,
        "skill_id": "synthetic-skill",
        "level": "FRESHER",
        "technology": "synthetic",
        "knowledge_objective": "Fixture",
        "stem": "SYNTHETIC?",
        "code_snippet": None,
        "options": [{"id": "yes", "text": "SYNTHETIC yes"}, {"id": "no", "text": "SYNTHETIC no"}],
        "correct_option": "yes",
        "explanation": "SYNTHETIC explanation",
        "distractor_explanations": [{"option_id": "no", "text": "SYNTHETIC distractor"}],
        "distractor_tags": [{"option_id": "no", "tag": "candidate-only"}],
        "source_ids": ["synthetic-chunk"],
        "difficulty_hint": "STANDARD",
    }


def response(value=None):
    return {
        "status": "completed",
        "output": [
            {
                "type": "message",
                "role": "assistant",
                "status": "completed",
                "content": [{"type": "output_text", "text": json.dumps(value or plan())}],
            }
        ],
        "usage": {"input_tokens": 7, "output_tokens": 8},
    }


def chat_response(value=None):
    return {
        "choices": [
            {
                "index": 0,
                "finish_reason": "stop",
                "message": {
                    "role": "assistant",
                    "content": json.dumps(value or plan()),
                    "refusal": None,
                },
            }
        ],
        "usage": {"prompt_tokens": 7, "completion_tokens": 8},
    }


class RecordingTransport:
    def __init__(self, result, s=None, request_id=None):
        self.request_id = request_id
        self.result, self.policy, self.calls = result, policy(s), []

    def post(self, spec, credentials, path, body, budget):
        self.calls.append((path, body, credentials.headers(spec)))
        return TransportResponse(self.result, self.request_id)

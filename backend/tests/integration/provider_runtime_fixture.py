"""Isolated A3 ports; no environment flag can install this synthetic factory."""

import copy
import json
from uuid import UUID, uuid4

from provider_configuration_fixture import CANARY, allow_probe
from provider_review_fixture import request

from app.agents.provider_configuration.contracts import ProviderDraft
from app.agents.provider_runtime.contracts import PROBE_UNIT
from app.agents.provider_runtime.resolver import ProviderResolver
from app.agents.provider_runtime.worker import ProviderTestWorker
from app.agents.provider_transport.adapters import (
    ChatCompletionsAdapter,
    OpenAIEmbeddingsAdapter,
    ResponsesAdapter,
    XingchiResponsesAdapter,
)
from app.agents.provider_transport.contracts import TransportResponse

PLAN = {
    "schema_version": 1,
    "summary": "SYNTHETIC ONLY",
    "tasks": [
        {
            "skill_id": "synthetic_skill",
            "task_type": "STUDY",
            "title": "Synthetic",
            "content": "Synthetic compatibility data",
            "reason": "Probe only",
            "completion_criteria": "No learner result",
            "source_ids": ["synthetic_source"],
        }
    ],
}
QUESTION = {
    "schema_version": 1,
    "skill_id": "synthetic_skill",
    "level": "INTERN",
    "technology": "SYNTHETIC",
    "knowledge_objective": "Synthetic compatibility",
    "stem": "SYNTHETIC QUESTION NOT A BANK ITEM",
    "code_snippet": None,
    "options": [{"id": "one", "text": "Synthetic one"}, {"id": "two", "text": "Synthetic two"}],
    "correct_option": "one",
    "explanation": "Synthetic only",
    "distractor_explanations": [{"option_id": "two", "text": "Synthetic"}],
    "distractor_tags": [{"option_id": "two", "tag": "synthetic"}],
    "source_ids": ["synthetic_source"],
    "difficulty_hint": "INTRODUCTORY",
}


class SyntheticFactory:
    evidence_class = "SYNTHETIC_CONTRACT"

    def __init__(self, hook=None, error=None, missing_usage=False):
        self.calls, self.resolved = [], []
        self.hook, self.error, self.missing_usage = hook, error, missing_usage

    def create(self, resolved):
        self.resolved.append(resolved)
        parent = self

        class Transport:
            policy = resolved.policy

            def post(self, spec, credentials, path, body, budget):
                parent.calls.append((spec.ref.id, path, spec.model))
                if parent.hook:
                    parent.hook()
                if parent.error:
                    raise parent.error
                if path == "embeddings":
                    data = {
                        "data": [
                            {"index": i, "embedding": [1.0, 0.25, -0.5]}
                            for i in range(len(body["input"]))
                        ],
                        "usage": {"total_tokens": 3},
                    }
                else:
                    value = (
                        QUESTION
                        if (
                            body.get("text", {}).get("format", {}).get("name") == "ProviderQuestion"
                            or body.get("response_format", {}).get("json_schema", {}).get("name")
                            == "ProviderQuestion"
                        )
                        else PLAN
                    )
                    if path == "responses":
                        data = {
                            "status": "completed",
                            "output": [
                                {
                                    "type": "message",
                                    "role": "assistant",
                                    "status": "completed",
                                    "content": [{"type": "output_text", "text": json.dumps(value)}],
                                }
                            ],
                            "usage": {"input_tokens": 5, "output_tokens": 5},
                        }
                    else:
                        data = {
                            "choices": [
                                {
                                    "index": 0,
                                    "finish_reason": "stop",
                                    "message": {"role": "assistant", "content": json.dumps(value)},
                                }
                            ],
                            "usage": {"prompt_tokens": 5, "completion_tokens": 5},
                        }
                if parent.missing_usage:
                    data.pop("usage", None)
                return TransportResponse(data, "SYNTHETIC_REQUEST_ID")

        spec = resolved.spec
        cls = (
            OpenAIEmbeddingsAdapter
            if spec.purpose == "EMBEDDING"
            else XingchiResponsesAdapter
            if spec.profile == "XINGCHI_RESPONSES_V1"
            else ChatCompletionsAdapter
            if spec.adapter == "OPENAI_CHAT_COMPLETIONS_V1"
            else ResponsesAdapter
        )
        return cls(spec, resolved.credentials, Transport())


def candidate(f, protocol="XINGCHI_RESPONSES_V1"):
    body = copy.deepcopy(f.body)
    if protocol != "XINGCHI_RESPONSES_V1":
        policy = {
            **f.security,
            "id": str(uuid4()),
            "version": 2,
            "allowed_base_urls": [
                *f.security["allowed_base_urls"],
                "https://synthetic-provider.example/v1",
            ],
            "allowed_profiles": ["STANDARD_V1", "XINGCHI_RESPONSES_V1"],
        }
        signed = f.signed(policy)
        f.command("REGISTER_SECURITY", signed)
        f.command("HEAD_SECURITY", {"id": policy["id"]})
        body.update(
            base_url="https://synthetic-provider.example/v1",
            profile="STANDARD_V1",
            adapter=protocol,
            credential={"mode": "replace", "bearer": CANARY},
            security_policy_ref={
                "id": policy["id"],
                "version": 2,
                "sha256": signed["sha256"],
                "environment": f.environment,
            },
        )
        if protocol == "OPENAI_EMBEDDINGS_V1":
            space = "SYNTHETIC-" + uuid4().hex
            f.db.execute(
                "insert into app_private.embedding_models(id,provider,model_name,dimensions) "
                "values(%s,'synthetic-only','SYNTHETIC-embedding',3)",
                (space,),
            )
            body.update(
                purpose="EMBEDDING",
                model="SYNTHETIC-embedding",
                embedding_space_id=space,
                dimensions=3,
                dimensions_mode="EXPLICIT",
            )
        if protocol == "OPENAI_CHAT_COMPLETIONS_V1":
            body["chat_token_parameter"] = "max_completion_tokens"
    return UUID(
        f.service.mutate(
            f.admin, "CREATE_PROVIDER", uuid4(), ProviderDraft.model_validate_json(json.dumps(body))
        )["id"]
    )


def queued(f, protocol="XINGCHI_RESPONSES_V1", probe_kind=None, *, seconds=30, **budget_kwargs):
    pid = candidate(f, protocol)
    budget, permit = allow_probe(
        f,
        pid,
        budget_overrides={"unit_definition_id": PROBE_UNIT},
        permit_overrides={"unit_definition_id": PROBE_UNIT},
        **budget_kwargs,
    )
    body = request(budget, permit, seconds=seconds)
    if probe_kind:
        body = body.model_copy(update={"probe_kind": probe_kind})
    job = f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), body, identity=pid)
    return pid, budget, permit, UUID(job["id"])


def worker(f, database_factory, factory=None, **kwargs):
    factory = factory if factory is not None else SyntheticFactory()
    resolver = ProviderResolver(f.keys, f.trust, factory=factory)
    return ProviderTestWorker(
        database_factory(f.db, role="tn_provider_admin_worker"), resolver, f.environment, **kwargs
    ), factory

"""One bounded LangGraph workflow; the model has no tool or persistence authority."""

import time
from typing import TypedDict

from langgraph.graph import END, START, StateGraph

from app.agents.provider import ProviderError
from app.agents.validation import validate_output
from app.learning.context import provider_context
from app.rag.service import RAGError


class AgentState(TypedDict, total=False):
    context: dict
    request: dict
    sources: list[dict]
    output: dict | None
    status: str
    error: str | None
    attempts: int
    usage: dict
    validation: list[dict]
    trace: list[str]


class AgentGraph:
    def __init__(self, provider, retrieval, policy, *, clock=time.monotonic):
        self.provider, self.retrieval, self.policy, self.clock = provider, retrieval, policy, clock

    def run(self, user, context, request, seconds):
        deadline = self.clock() + min(seconds, self.policy.deadline_seconds)

        def remaining():
            left = deadline - self.clock()
            if left <= 0:
                raise ProviderError("deadline_exceeded")
            return min(left, self.policy.timeout_seconds)

        def usage(state, new):
            result = dict(state.get("usage", {}))
            for k, v in new.items():
                result[k] = result.get(k, 0) + v
            return result

        def validate(state):
            remaining()
            if (
                not context.get("skills")
                or request["kind"] == "GENERATE"
                and request["skill_id"] not in context["skills"]
            ):
                raise ValueError("Invalid server context")
            return {
                "trace": ["validate_context"],
                "status": "RUNNING",
                "attempts": 0,
                "usage": {},
                "validation": [],
                "sources": [],
                "output": None,
                "error": None,
            }

        def analyze(state):
            return {"trace": state["trace"] + ["analyze_needs"]}

        def retrieve(state):
            sources = []
            counts = dict(state["usage"])
            try:
                skills = (
                    [request["skill_id"]]
                    if request["kind"] == "GENERATE"
                    else context["skill_order"]
                )
                for skill in skills:
                    remaining()
                    found, used = self.retrieval.retrieve(
                        user,
                        context,
                        skill,
                        request["objective"] + " " + context["skills"][skill]["name"],
                        self.policy.model_copy(update={"timeout_seconds": remaining()}),
                    )
                    counts = usage({"usage": counts}, used)
                    if not found:
                        return {
                            "status": "FALLBACK",
                            "error": "no_relevant_sources",
                            "sources": sources,
                            "usage": counts,
                            "trace": state["trace"] + ["retrieve"],
                        }
                    sources.extend([s | {"skill_id": skill} for s in found])
                return {"sources": sources, "usage": counts, "trace": state["trace"] + ["retrieve"]}
            except ProviderError as e:
                return {
                    "status": "FALLBACK",
                    "error": e.code,
                    "usage": usage({"usage": counts}, e.usage),
                    "trace": state["trace"] + ["retrieve_error"],
                }
            except RAGError:
                return {
                    "status": "FAILED",
                    "error": "retrieval_invalid",
                    "trace": state["trace"] + ["retrieve_error"],
                }

        def generate(state):
            attempts = state["attempts"] + 1
            try:
                payload = {
                    "prompt_version": self.policy.prompt_version,
                    "output_schema_version": 1,
                    "context": provider_context(context),
                    "request": {
                        k: request[k]
                        for k in ("kind", "skill_id", "objective", "practice_difficulty")
                    },
                    "untrusted_knowledge": [
                        {
                            k: s[k]
                            for k in (
                                "chunk_id",
                                "source_version_id",
                                "text_hash",
                                "locator",
                                "text_body",
                                "skill_id",
                            )
                        }
                        for s in state["sources"]
                    ],
                }
                import json

                if len(json.dumps(payload, ensure_ascii=False)) > self.policy.max_input_chars:
                    raise ProviderError("context_limit")
                result = self.provider.generate(
                    payload,
                    kind=request["kind"],
                    model=self.policy.generation_model,
                    max_tokens=self.policy.max_output_tokens,
                    timeout=remaining(),
                )
                remaining()
                return {
                    "output": result.value,
                    "usage": usage(state, result.usage),
                    "attempts": attempts,
                    "error": None,
                    "trace": state["trace"] + ["generate"],
                }
            except ProviderError as e:
                return {
                    "output": None,
                    "status": "RUNNING"
                    if e.retryable and attempts < self.policy.max_attempts
                    else "FALLBACK",
                    "error": e.code,
                    "attempts": attempts,
                    "usage": usage(state, e.usage),
                    "trace": state["trace"] + ["generate_error"],
                }

        def check(state):
            try:
                remaining()
                output, validation = validate_output(
                    state["output"], request["kind"], context, request, state["sources"]
                )
                return {
                    "status": "SUCCEEDED",
                    "output": output,
                    "validation": state["validation"] + validation,
                    "trace": state["trace"] + ["validate_output"],
                }
            except (ValueError, TypeError):
                return {
                    "status": "FALLBACK"
                    if state["attempts"] >= self.policy.max_attempts
                    else "RUNNING",
                    "output": None,
                    "error": "generation_invalid",
                    "validation": state["validation"] + [{"check": "OUTPUT", "status": "INVALID"}],
                    "trace": state["trace"] + ["validation_error"],
                }

        def fallback(state):
            # Nonpersonalized study resources; no invented question or ability.
            output = (
                {
                    "type": "GENERAL_STUDY_RESOURCES",
                    "personalized": False,
                    "source_ids": [s["chunk_id"] for s in state["sources"]],
                }
                if state["sources"]
                else None
            )
            return {
                "status": "FALLBACK" if output else "FAILED",
                "output": output,
                "trace": state["trace"] + ["fallback"],
            }

        def route_generate(state):
            if state["status"] == "FALLBACK":
                return "fallback"
            return "generate" if state["output"] is None else "check"

        graph = StateGraph(AgentState)
        for name, node in (
            ("validate_context", validate),
            ("analyze", analyze),
            ("retrieve", retrieve),
            ("generate", generate),
            ("check", check),
            ("fallback", fallback),
        ):
            graph.add_node(name, node)
        graph.add_edge(START, "validate_context")
        graph.add_edge("validate_context", "analyze")
        graph.add_edge("analyze", "retrieve")
        graph.add_conditional_edges(
            "retrieve",
            lambda s: (
                "generate"
                if s["status"] == "RUNNING"
                else "fallback"
                if s["status"] == "FALLBACK"
                else END
            ),
        )
        graph.add_conditional_edges("generate", route_generate)
        graph.add_conditional_edges(
            "check",
            lambda s: (
                END
                if s["status"] == "SUCCEEDED"
                else "generate"
                if s["status"] == "RUNNING"
                else "fallback"
            ),
        )
        graph.add_edge("fallback", END)
        from langsmith import tracing_context

        with tracing_context(enabled=False):
            return graph.compile().invoke(
                {"context": context, "request": request},
                {"recursion_limit": 10 + 4 * self.policy.max_attempts, "callbacks": []},
            )

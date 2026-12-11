"""Deterministic structure/grounding checks are not semantic/expert approval."""

import hashlib
import json

from app.agents.contracts import PlanDraft, QuestionDraft


def validate_output(raw, kind, context, request, sources):
    value = (
        (PlanDraft if kind in ("PLAN", "ADJUST") else QuestionDraft)
        .model_validate(raw)
        .model_dump(mode="json")
    )
    available = {}
    for source in sources:
        available.setdefault(source["chunk_id"], set()).add(source["skill_id"])

    def refs(ids, skill):
        if len(set(ids)) != len(ids) or any(
            i not in available or skill not in available[i] for i in ids
        ):
            raise ValueError("Unknown or out-of-skill source references")

    if kind in ("PLAN", "ADJUST"):
        positions = {}
        for i, task in enumerate(value["tasks"]):
            key = task["skill_id"]
            if key not in context["skills"]:
                raise ValueError("Unknown task skill")
            refs(task["source_ids"], key)
            positions.setdefault(key, i)
        for edge in context["prerequisites"]:
            if (
                edge["skill_id"] in positions
                and edge["prerequisite_id"] in positions
                and positions[edge["prerequisite_id"]] > positions[edge["skill_id"]]
            ):
                raise ValueError("Prerequisite order invalid")
    else:
        ids = [x["id"] for x in value["options"]]
        texts = [" ".join(x["text"].casefold().split()) for x in value["options"]]
        if (
            len(ids) != len(set(ids))
            or len(texts) != len(set(texts))
            or value["correct_option"] not in ids
        ):
            raise ValueError("Invalid or duplicate options/key")
        if (
            value["skill_id"] != request["skill_id"]
            or value["level"] != context["level"]
            or value["technology"] != context["technology"]
            or value["difficulty_hint"] != request["practice_difficulty"]
            or value["knowledge_objective"] != request["objective"]
        ):
            raise ValueError("Generated question scope mismatch")
        wrong = set(ids) - {value["correct_option"]}
        if set(value["distractor_explanations"]) != wrong or set(value["distractor_tags"]) - wrong:
            raise ValueError("Distractor annotations mismatch")
        refs(value["source_ids"], value["skill_id"])
    return value, [
        {"check": "STRUCTURE", "status": "PASS"},
        {"check": "SOURCE_ALLOWLIST", "status": "PASS"},
        {"check": "SEMANTIC_CORRECTNESS_AND_NEAR_FAMILY", "status": "UNKNOWN_EXPERT_REQUIRED"},
    ]


def content_hash(value):
    return hashlib.sha256(
        json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()
    ).hexdigest()

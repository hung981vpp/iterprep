"""Server-owned model bundle and Assessment adapters. No HTTP or SQL in diagnosis."""

from typing import Literal

from pydantic import Field, model_validator

from app.diagnosis.engine import (
    ENGINE_VERSION,
    DiagnosisModel,
    DiagnosisState,
    Frozen,
    Text,
    initialize,
    restore,
    summarize,
    update,
)


class ModelBundle(Frozen):
    schema_version: Literal[1]
    engine_version: Literal[ENGINE_VERSION]
    models: tuple[DiagnosisModel, ...] = Field(max_length=256)

    @model_validator(mode="after")
    def unique(self):
        if len({(m.skill_id, m.scope_id) for m in self.models}) != len(self.models):
            raise ValueError("Only one pinned model per skill/scope")
        if len({m.model_id for m in self.models}) != len(self.models):
            raise ValueError("Duplicate model identity")
        return self

    def pin(self):
        return {"bundle": self.to_dict(), "fingerprints": [m.fingerprint for m in self.models]}


class Outcome(Frozen):
    model_id: Text
    scope_id: Text
    reason: Text
    updated_hypotheses: tuple[Text, ...]


class KnowledgeState(Frozen):
    schema_version: Literal[1]
    engine_version: Literal[ENGINE_VERSION]
    skill_id: Text
    context_id: Text
    states: tuple[DiagnosisState, ...]
    last_item_id: Text | None
    last_outcomes: tuple[Outcome, ...]


def bundle_from_settings(settings, *, allow_test=False):
    if "knowledge_diagnosis" not in settings:
        return None  # Absence alone preserves the accepted Phase 5 behavior.
    bundle = ModelBundle.from_dict(settings["knowledge_diagnosis"])
    for model in bundle.models:
        if model.validation_status != "VALIDATED":
            raise ValueError("An activated diagnosis model must be validated")
        if model.data_scope != "OPERATIONAL" and not (
            allow_test and model.data_scope == "SYNTHETIC"
        ):
            raise ValueError("Diagnosis model is outside the operational/test scope")
        if model.provenance.author_type == "SYNTHETIC" and not allow_test:
            raise ValueError("Synthetic provenance cannot be activated by the runtime service")
        if model.policy and model.policy.data_scope != model.data_scope:
            raise ValueError("Diagnosis policy scope mismatch")
    return bundle


def validate_catalog(bundle, skill_ids, questions):
    """Question identity/family/all observable IDs, never infer likelihoods from distractor tags."""
    lookup = {str(q["id"]): q for q in questions}
    for model in bundle.models:
        if model.skill_id not in skill_ids:
            raise ValueError("Diagnosis model skill outside measurement scope")
        for mapping in model.questions:
            q = lookup.get(mapping.question_version_id)
            if (
                q is None
                or str(q["skill_id"]) != model.skill_id
                or str(q["family_key"]) != mapping.family_id
                or set(mapping.option_ids) != {o["id"] for o in q["options"]}
            ):
                raise ValueError("Diagnosis mapping differs from exact question version")


def pinned_bundle(scope, *, allow_test=False):
    bundle = bundle_from_settings(scope["measurement_settings"], allow_test=allow_test)
    if bundle is None:
        if "knowledge_diagnosis" in scope:
            raise ValueError("Unexpected diagnosis snapshot")
    elif bundle.pin() != scope.get("knowledge_diagnosis"):
        raise ValueError("Diagnosis model snapshot mismatch")
    return bundle


def initialize_skill(bundle, skill_id, context_id):
    if bundle is None:
        return None
    models = tuple(m for m in bundle.models if m.skill_id == skill_id)
    return KnowledgeState(
        schema_version=1,
        engine_version=ENGINE_VERSION,
        skill_id=skill_id,
        context_id=context_id,
        states=tuple(initialize(m, context_id) for m in models),
        last_item_id=None,
        last_outcomes=(),
    ).to_dict()


def restore_skill(bundle, info, skill_id, context_id):
    raw = info.get("knowledge_diagnosis")
    if bundle is None:
        if "knowledge_diagnosis" in info:
            raise ValueError("Unexpected diagnosis state for legacy configuration")
        return None
    if raw is None:
        raise ValueError("Missing activated diagnosis state")
    envelope = KnowledgeState.from_dict(raw)
    models = tuple(m for m in bundle.models if m.skill_id == skill_id)
    if envelope.skill_id != skill_id or envelope.context_id != context_id:
        raise ValueError("Diagnosis skill/context mismatch")
    if tuple((s.model_id, s.scope_id) for s in envelope.states) != tuple(
        (m.model_id, m.scope_id) for m in models
    ):
        raise ValueError("Missing or unexpected diagnosis scope state")
    for model, state in zip(models, envelope.states, strict=True):
        restore(state.to_dict(), model, context_id=context_id)
        if state.observation_count != info["posterior"]["answered_count"]:
            raise ValueError("Diagnosis observation count differs from primary-skill answers")
    if envelope.last_item_id is not None:
        if any(
            not s.observations or s.observations[-1].evidence.item_id != envelope.last_item_id
            for s in envelope.states
        ):
            raise ValueError("Diagnosis envelope item mismatch")
        if tuple(o.model_id for o in envelope.last_outcomes) != tuple(m.model_id for m in models):
            if models:
                raise ValueError("Diagnosis envelope outcome mismatch")
    if envelope.last_item_id is None and any(s.observation_count for s in envelope.states):
        raise ValueError("Missing diagnosis last item")
    if envelope.last_item_id is not None and models:
        for model, state, outcome in zip(
            models, envelope.states, envelope.last_outcomes, strict=True
        ):
            record = state.observations[-1]
            reason = (
                "PARTIAL"
                if record.updated and record.skipped
                else "UPDATED"
                if record.updated
                else record.skipped[0].reason
            )
            if (
                outcome.scope_id != model.scope_id
                or outcome.reason != reason
                or outcome.updated_hypotheses != record.updated
            ):
                raise ValueError("Corrupt diagnosis outcome metadata")
    if envelope.last_item_id is not None and not models:
        expected = (
            Outcome(model_id="*", scope_id="*", reason="NO_MODEL_FOR_SKILL", updated_hypotheses=()),
        )
        if envelope.last_outcomes != expected:
            raise ValueError("Corrupt no-model outcome")
    return envelope


def answer_skill(bundle, info, skill_id, context_id, evidence):
    envelope = restore_skill(bundle, info, skill_id, context_id)
    if envelope is None:
        return None
    models = tuple(m for m in bundle.models if m.skill_id == skill_id)
    results = tuple(update(m, s, evidence) for m, s in zip(models, envelope.states, strict=True))
    outcomes = tuple(
        Outcome(
            model_id=m.model_id,
            scope_id=m.scope_id,
            reason=r.reason,
            updated_hypotheses=r.updated_hypotheses,
        )
        for m, r in zip(models, results, strict=True)
    )
    if not models:
        outcomes = (
            Outcome(model_id="*", scope_id="*", reason="NO_MODEL_FOR_SKILL", updated_hypotheses=()),
        )
    return KnowledgeState(
        schema_version=1,
        engine_version=ENGINE_VERSION,
        skill_id=skill_id,
        context_id=context_id,
        states=tuple(r.state for r in results),
        last_item_id=evidence.item_id,
        last_outcomes=outcomes,
    ).to_dict()


def internal_result(bundle, info, skill_id, context_id, *, ability_eligible):
    envelope = restore_skill(bundle, info, skill_id, context_id)
    if envelope is None:
        return None
    models = tuple(m for m in bundle.models if m.skill_id == skill_id)
    summaries = []
    for model, state in zip(models, envelope.states, strict=True):
        summary = summarize(model, state)
        summaries.append(
            {
                "model_id": model.model_id,
                "model_version": model.version,
                "model_fingerprint": model.fingerprint,
                "scope_id": model.scope_id,
                "interpretation": summary["interpretation"],
                "outside_hypotheses": summary["outside_hypotheses"],
                "hypotheses": [
                    dict(
                        h,
                        publication_eligible=bool(ability_eligible and h["publication_eligible"]),
                        status=(
                            "INSUFFICIENT"
                            if h["status"] == "QUALIFIED" and not ability_eligible
                            else h["status"]
                        ),
                    )
                    for h in summary["hypotheses"]
                ],
            }
        )
    return {
        "models": summaries,
        "learner_projection": "NOT_IMPLEMENTED",
        "evidence_valid_at_publication": bool(ability_eligible),
    }

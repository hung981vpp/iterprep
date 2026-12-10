"""Server-owned model bundle and Assessment adapters. No HTTP or SQL in diagnosis."""

import hashlib
import json
from typing import Literal
from uuid import UUID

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


class ModelApplication(Frozen):
    model_id: Text
    framework_id: Text
    framework_version: int = Field(gt=0)
    scale_link_version: int = Field(gt=0)
    evidence_ref: Text

    @model_validator(mode="after")
    def identity(self):
        if str(UUID(self.framework_id)) != self.framework_id:
            raise ValueError("Canonical framework identity required")
        return self


class ModelBundle(Frozen):
    schema_version: Literal[2]
    engine_version: Literal[ENGINE_VERSION]
    models: tuple[DiagnosisModel, ...] = Field(max_length=256)
    applications: tuple[ModelApplication, ...] = Field(max_length=4096)

    @model_validator(mode="after")
    def unique(self):
        lookup = {m.model_id: m for m in self.models}
        if len(lookup) != len(self.models):
            raise ValueError("Duplicate model identity")
        if {a.model_id for a in self.applications} != set(lookup):
            raise ValueError(
                "Every model requires explicit framework application; no unknown model"
            )
        if len(
            {(a.model_id, a.framework_id, a.framework_version) for a in self.applications}
        ) != len(self.applications):
            raise ValueError("Duplicate framework application")
        scopes = set()
        for a in self.applications:
            m = lookup[a.model_id]
            key = (a.framework_id, a.framework_version, m.skill_id, m.scope_id)
            if key in scopes:
                raise ValueError("Ambiguous models for the same framework/skill/scope")
            scopes.add(key)
        return self

    @property
    def fingerprint(self):
        return hashlib.sha256(
            json.dumps(
                self.to_dict(), sort_keys=True, separators=(",", ":"), allow_nan=False
            ).encode()
        ).hexdigest()

    def pin(self, scope):
        applications = tuple(
            a
            for a in self.applications
            if (a.framework_id, a.framework_version)
            == (str(scope["framework_id"]), scope["framework_version"])
        )
        identifiers = {a.model_id for a in applications}
        active = ModelBundle(
            schema_version=2,
            engine_version=ENGINE_VERSION,
            models=tuple(m for m in self.models if m.model_id in identifiers),
            applications=applications,
        )
        return {
            "schema_version": 2,
            "config_id": str(scope["config_id"]),
            "config_version": scope["config_version"],
            "framework_id": str(scope["framework_id"]),
            "framework_version": scope["framework_version"],
            "source_bundle_fingerprint": self.fingerprint,
            "active_model_ids": [m.model_id for m in active.models],
            "fingerprints": [m.fingerprint for m in active.models],
            "bundle": active.to_dict(),
        }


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
    links = {
        (link["framework_id"], link["framework_version"]): link
        for link in settings["framework_scale_links"]
    }
    for application in bundle.applications:
        link = links.get((application.framework_id, application.framework_version))
        if link is None or link["link_version"] != application.scale_link_version:
            raise ValueError("Model application requires exact framework-scale linkage")
    return bundle


def validate_catalog(bundle, questions, frameworks):
    """Validate ALL declared models before projection; candidate tags never become likelihoods."""
    lookup = {str(q["id"]): q for q in questions}
    membership = {(str(f["id"]), f["version"], str(f["skill_id"])) for f in frameworks}
    models = {m.model_id: m for m in bundle.models}
    for application in bundle.applications:
        model = models[application.model_id]
        if (
            application.framework_id,
            application.framework_version,
            model.skill_id,
        ) not in membership:
            raise ValueError("Diagnosis model skill outside declared framework version")
    for model in bundle.models:
        for mapping in model.questions:
            q = lookup.get(mapping.question_version_id)
            if (
                q is None
                or str(q["skill_id"]) != model.skill_id
                or str(q["family_key"]) != mapping.family_id
                or set(mapping.option_ids) != {o["id"] for o in q["options"]}
            ):
                raise ValueError("Diagnosis mapping differs from exact question version")
            if (
                mapping.validation_status == "VALIDATED"
                and mapping.content_hash != q["content_hash"]
            ):
                raise ValueError(
                    "Validated likelihood content identity mismatch; revalidation required"
                )


def pinned_bundle(scope, *, allow_test=False):
    bundle = bundle_from_settings(scope["measurement_settings"], allow_test=allow_test)
    if bundle is None:
        if "knowledge_diagnosis" in scope:
            raise ValueError("Unexpected diagnosis snapshot")
        return None
    expected = bundle.pin(scope)
    if expected != scope.get("knowledge_diagnosis"):
        raise ValueError("Diagnosis model scope/snapshot mismatch")
    return ModelBundle.from_dict(expected["bundle"])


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

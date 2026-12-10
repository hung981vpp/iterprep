"""Versioned pure selectors. Callers supply only live hard-eligible, frozen candidates.

No HTTP, database, answer key, mutable RNG or evidence updates live here.
"""

import hashlib
import json
import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.assessment.psychometrics import PosteriorState, expected_information
from app.diagnosis.engine import (
    DiagnosisModel,
    DiagnosisState,
    compatible,
    components,
    expected_information_gain,
    restore,
)

VERSION = "adaptive-selection-1.0.0-dev"
NORMALIZATION = "SYSTEM_DESIGN_V1"
Strategy = Literal["RANDOM_V1", "RULE_BASED_V1", "IRT_CAT_V1", "GACAT_V1"]
WEIGHT_TOLERANCE = 1e-12


class Frozen(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True, allow_inf_nan=False)


class Weights(Frozen):
    alpha: float = Field(ge=0, le=1)
    beta: float = Field(ge=0, le=1)
    gamma: float = Field(ge=0, le=1)
    delta: float = Field(ge=0, le=1)

    @model_validator(mode="after")
    def unit_sum(self):
        if abs(math.fsum(self.model_dump().values()) - 1) > WEIGHT_TOLERANCE:
            raise ValueError("Selection weights must sum to one within 1e-12")
        return self


class CoverageScope(Frozen):
    framework_id: str = Field(min_length=1)
    framework_version: int = Field(gt=0)
    targets: dict[str, int]

    @model_validator(mode="after")
    def counts(self):
        if not self.targets or any(
            not k or type(v) is not int or v < 1 for k, v in self.targets.items()
        ):
            raise ValueError("Explicit positive coverage targets required")
        return self


class AdaptivePolicy(Frozen):
    version: Literal[VERSION]
    strategy: Strategy
    normalization: Literal[NORMALIZATION]
    purpose: Literal["TEST", "OPERATIONAL"]
    accepted: bool
    evidence_ref: str = Field(min_length=1)
    coverage: tuple[CoverageScope, ...]
    excluded_questions: tuple[str, ...]
    excluded_parameters: tuple[str, ...]
    excluded_families: tuple[str, ...]
    weights: Weights | None
    random_seed: str | None
    rule_initial_b: float | None
    rule_step: float | None

    @field_validator(
        "coverage", "excluded_questions", "excluded_parameters", "excluded_families", mode="before"
    )
    @classmethod
    def json_sequences(cls, value):
        return tuple(value) if isinstance(value, list) else value

    @model_validator(mode="after")
    def complete(self):
        if not self.accepted or not self.evidence_ref.strip():
            raise ValueError("Selection policy requires acceptance and provenance")
        if not self.coverage or len(
            {(s.framework_id, s.framework_version) for s in self.coverage}
        ) != len(self.coverage):
            raise ValueError("Unique explicit framework coverage scopes required")
        for values in (self.excluded_questions, self.excluded_parameters, self.excluded_families):
            if len(set(values)) != len(values) or any(not x.strip() for x in values):
                raise ValueError("Invalid exclusion identities")
        if (self.strategy == "GACAT_V1") != (self.weights is not None):
            raise ValueError("Only GACAT uses an explicit weighted sum")
        if self.strategy == "RANDOM_V1":
            if not self.random_seed or not self.random_seed.strip():
                raise ValueError("Random strategy requires a server-owned seed")
        elif self.random_seed is not None:
            raise ValueError("Unexpected random seed")
        if self.strategy == "RULE_BASED_V1":
            if self.rule_initial_b is None or self.rule_step is None or self.rule_step <= 0:
                raise ValueError("Rule strategy requires explicit initial target and positive step")
        elif self.rule_initial_b is not None or self.rule_step is not None:
            raise ValueError("Unexpected staircase configuration")
        return self

    def targets(self, framework_id, framework_version, skills, minimum, maximum):
        match = next(
            (
                s
                for s in self.coverage
                if (s.framework_id, s.framework_version) == (str(framework_id), framework_version)
            ),
            None,
        )
        if match is None or set(match.targets) != set(skills):
            raise ValueError("Coverage scope differs from exact framework version")
        if (
            any(v < minimum for v in match.targets.values())
            or sum(match.targets.values()) > maximum
        ):
            raise ValueError("Coverage cannot weaken stop minima or exceed budget")
        return dict(match.targets)

    def excludes(self, candidate):
        return (
            str(candidate["question_version_id"]) in self.excluded_questions
            or str(candidate["parameter_id"]) in self.excluded_parameters
            or str(candidate["family_key"]) in self.excluded_families
        )


def fingerprint(value):
    return hashlib.sha256(
        json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8")
    ).hexdigest()


def finite(value, name):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError(f"Finite numeric {name} required")
    return float(value)


def integer(value, name, minimum=0):
    if type(value) is not int or value < minimum:
        raise ValueError(f"Invalid {name}")
    return value


@dataclass(frozen=True)
class Context:
    context_id: str
    issuance_index: int
    remaining: int
    posteriors: Mapping[str, PosteriorState]
    counts: Mapping[str, int]
    targets: Mapping[str, int]
    role_weights: Mapping[str, float]
    config_fingerprint: str
    scope_fingerprint: str
    models: tuple[DiagnosisModel, ...] = ()
    diagnosis_states: tuple[DiagnosisState, ...] = ()
    # Chronological (skill, correctness), derived from server-owned answers only.
    history: tuple[tuple[str, bool], ...] = ()
    model_scope_fingerprint: str | None = None

    def validate(self):
        keys = set(self.posteriors)
        if not keys or any(set(x) != keys for x in (self.counts, self.targets, self.role_weights)):
            raise ValueError("Selection skill scope mismatch")
        if not self.context_id or not self.config_fingerprint or not self.scope_fingerprint:
            raise ValueError("Missing selection snapshot identity")
        integer(self.issuance_index, "issuance index", 1)
        integer(self.remaining, "remaining budget", 1)
        for k in keys:
            integer(self.counts[k], "answered count")
            integer(self.targets[k], "coverage target", 1)
            if self.posteriors[k].answered_count != self.counts[k]:
                raise ValueError("Posterior/count mismatch")
            if finite(self.role_weights[k], "role weight") <= 0:
                raise ValueError("Positive published framework weights required")
            # Validate grid/log weights without altering the accepted Phase 4 engine.
            PosteriorState.from_dict(
                self.posteriors[k].to_dict(), expected_config=self.posteriors[k].config
            )
        models = {m.model_id: m for m in self.models}
        states = {s.model_id: s for s in self.diagnosis_states}
        if (
            len(models) != len(self.models)
            or len(states) != len(self.diagnosis_states)
            or set(models) != set(states)
        ):
            raise ValueError("Activated diagnosis model/state mismatch")
        if models and not self.model_scope_fingerprint:
            raise ValueError("Missing activated model scope identity")
        for key, model in models.items():
            if model.skill_id not in keys or model.validation_status != "VALIDATED":
                raise ValueError("Invalid activated model scope")
            compatible(model, states[key], self.context_id)
            restore(states[key].to_dict(), model, context_id=self.context_id)
        if any(k not in keys or type(correct) is not bool for k, correct in self.history):
            raise ValueError("Invalid server answer history")
        if self.history and {k: sum(s == k for s, _ in self.history) for k in keys} != dict(
            self.counts
        ):
            raise ValueError("History/count mismatch")


@dataclass(frozen=True)
class Decision:
    candidate: dict | None
    trace: dict
    stop_reason: str | None = None


def feasible(
    candidates: Sequence[dict],
    counts: Mapping[str, int],
    targets: Mapping[str, int],
    remaining: int,
):
    """One primary skill per family. A choice must leave every minimum achievable."""
    integer(remaining, "remaining budget")
    if set(counts) != set(targets):
        raise ValueError("Coverage skill mismatch")
    for k in targets:
        integer(counts[k], "coverage count")
        integer(targets[k], "coverage target", 1)
    family_skills = {}
    for q in candidates:
        skill, family = str(q["skill_id"]), str(q["family_key"])
        if skill not in targets or (family in family_skills and family_skills[family] != skill):
            raise ValueError("Ambiguous family/primary-skill scope")
        family_skills[family] = skill
    deficits = {k: max(0, targets[k] - counts[k]) for k in targets}
    available = {k: sum(s == k for s in family_skills.values()) for k in targets}
    diagnostic = {
        "version": "PRIMARY_FAMILY_FEASIBILITY_V1",
        "remaining": remaining,
        "deficits": deficits,
        "available_families": available,
    }
    if sum(deficits.values()) > remaining or any(available[k] < deficits[k] for k in targets):
        return [], diagnostic
    allowed = []
    for q in candidates:
        k = str(q["skill_id"])
        after = dict(deficits)
        after[k] = max(0, after[k] - 1)
        if sum(after.values()) <= remaining - 1 and all(
            available[s] - int(s == k) >= after[s] for s in targets
        ):
            allowed.append(q)
    return allowed, diagnostic


def diagnosis_gain(candidate, context):
    gains, reasons, applicable = [], set(), False
    states = {s.model_id: s for s in context.diagnosis_states}
    for model in context.models:
        if model.skill_id != str(candidate["skill_id"]):
            continue
        applicable = True
        q, supported, skipped = components(
            model, states[model.model_id], str(candidate["question_version_id"])
        )
        if q is not None and (
            q.family_id != str(candidate["family_key"])
            or (q.validation_status == "VALIDATED" and q.content_hash != candidate["content_hash"])
        ):
            raise ValueError("Likelihood content/family identity mismatch")
        reasons.update(s.reason for s in skipped)
        if supported:
            gains.append(
                expected_information_gain(model, states[model.model_id], q.question_version_id)
            )
    return (
        (max(gains), None)
        if gains
        else (0.0, ",".join(sorted(reasons)) if applicable and reasons else "NO_APPLICABLE_MODEL")
    )


def score_components(candidate, context):
    skill = str(candidate["skill_id"])
    info = 4 * float(
        expected_information(context.posteriors[skill], finite(candidate["b"], "difficulty"))
    )
    gain, missing = diagnosis_gain(candidate, context)
    relevance = finite(context.role_weights[skill], "role weight") / max(
        context.role_weights.values()
    )
    coverage = max(0, context.targets[skill] - context.counts[skill]) / max(
        1, context.targets[skill]
    )
    scores = {"I": info, "G": gain, "R": relevance, "C": coverage}
    if any(not math.isfinite(v) or not 0 <= v <= 1 for v in scores.values()):
        raise ValueError("Invalid normalized selection component")
    return scores, missing


def weighted_sum(scores, weights):
    weights = Weights.model_validate_json(weights.model_dump_json())
    if set(scores) != {"I", "G", "R", "C"} or any(
        not 0 <= finite(v, "score") <= 1 for v in scores.values()
    ):
        raise ValueError("Invalid score components")
    # Explicit keys: caller ordering must never change the mathematical definition.
    contributions = {
        "I": scores["I"] * weights.alpha,
        "G": scores["G"] * weights.beta,
        "R": scores["R"] * weights.gamma,
        "C": scores["C"] * weights.delta,
    }
    total = math.fsum(contributions.values())
    if not math.isfinite(total) or not 0 <= total <= 1 + WEIGHT_TOLERANCE:
        raise ValueError("Invalid weighted score")
    return min(1.0, total), contributions


def select(candidates: Sequence[dict], context: Context, policy: AdaptivePolicy) -> Decision:
    context.validate()
    # Re-validate typed inputs, including deliberately forged model_construct values.
    policy = AdaptivePolicy.model_validate_json(policy.model_dump_json())
    if policy.strategy == "RULE_BASED_V1" and len(context.history) != sum(context.counts.values()):
        raise ValueError("Complete server answer history required for the staircase")
    candidates = [q for q in candidates if not policy.excludes(q)]
    identities = {(str(q["question_version_id"]), str(q["parameter_id"])) for q in candidates}
    if len(identities) != len(candidates):
        raise ValueError("Duplicate candidate version/parameter")
    pool, constraint = feasible(candidates, context.counts, context.targets, context.remaining)
    if not pool:
        return Decision(
            None,
            {"coverage": constraint},
            "NO_ELIGIBLE_ITEMS" if not candidates else "COVERAGE_LIMIT",
        )
    evaluated = []
    for q in pool:
        values, missing = score_components(q, context)
        tie = (str(q["question_version_id"]), str(q["parameter_id"]))
        contributions = None
        if policy.strategy == "GACAT_V1":
            score, contributions = weighted_sum(values, policy.weights)
            rank = (-score, *tie)
        elif policy.strategy == "IRT_CAT_V1":
            score, rank = values["I"], (-values["I"], *tie)
            contributions = {"I": score, "G": 0.0, "R": 0.0, "C": 0.0}
        elif policy.strategy == "RANDOM_V1":
            draw = int(
                fingerprint([policy.random_seed, context.context_id, context.issuance_index, *tie]),
                16,
            )
            score, rank = draw / (2**256 - 1), (-draw, *tie)
        else:
            k = str(q["skill_id"])
            target = policy.rule_initial_b + policy.rule_step * sum(
                1 if correct else -1 for s, correct in context.history if s == k
            )
            target = finite(target, "staircase target")
            distance = finite(abs(finite(q["b"], "difficulty") - target), "staircase distance")
            score = 1 / (1 + distance)
            rank = (context.counts[k], distance, str(k), *tie)
        evaluated.append((rank, q, values, missing, score, contributions))
    _, chosen, values, missing, score, contributions = min(evaluated, key=lambda entry: entry[0])
    return Decision(
        chosen,
        {
            "method": policy.strategy,
            "selector_version": VERSION,
            "normalization": NORMALIZATION,
            "question_version_id": str(chosen["question_version_id"]),
            "parameter_id": str(chosen["parameter_id"]),
            "config_fingerprint": context.config_fingerprint,
            "scope_fingerprint": context.scope_fingerprint,
            "policy_fingerprint": fingerprint(json.loads(policy.model_dump_json())),
            "model_scope_fingerprint": context.model_scope_fingerprint,
            "model_fingerprints": {m.model_id: m.fingerprint for m in context.models},
            "state_fingerprint": fingerprint(
                {
                    "rasch": {k: s.to_dict() for k, s in sorted(context.posteriors.items())},
                    "diagnosis": [s.to_dict() for s in context.diagnosis_states],
                }
            ),
            "components": values,
            "weights": policy.weights.model_dump() if policy.weights else None,
            "contributions": contributions,
            "final_score": score,
            "candidate_count": len(candidates),
            "feasible_candidate_count": len(pool),
            "candidate_identity_hash": fingerprint(sorted(identities)),
            "selection_reason": {
                "RANDOM_V1": "keyed_uniform_rank",
                "RULE_BASED_V1": "fewest_answers_then_nearest_staircase_target",
                "IRT_CAT_V1": "maximum_expected_fisher_information",
                "GACAT_V1": "maximum_weighted_score",
            }[policy.strategy],
            "tie_break": (
                "primary_skill_uuid_then_question_version_uuid_then_parameter_uuid"
                if policy.strategy == "RULE_BASED_V1"
                else "question_version_uuid_then_parameter_uuid"
            ),
            "issuance_index": context.issuance_index,
            "missing_diagnosis_reason": missing,
            "coverage": constraint,
        },
    )

"""Independent binary Bayes diagnosis. No HTTP, database, LLM or Rasch dependencies."""

import hashlib
import json
import math
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

ENGINE_VERSION = "binary-bayes-1.0.0-dev"
STATE_SCHEMA_VERSION = 1
TOLERANCE = 1e-10
MAX_OBSERVATIONS = 10000  # Resource limit, not an evidence/conclusion threshold.
Text = Annotated[str, Field(min_length=1, max_length=4000)]
Probability = Annotated[float, Field(ge=0, le=1)]
Scope = Literal["OPERATIONAL", "RESEARCH", "SYNTHETIC"]
Status = Literal["CANDIDATE", "VALIDATED"]


class Frozen(BaseModel):
    model_config = ConfigDict(frozen=True, strict=True, extra="forbid", allow_inf_nan=False)

    @model_validator(mode="after")
    def nonblank(self):
        if any(isinstance(value, str) and not value.strip() for value in self.__dict__.values()):
            raise ValueError("Blank identifiers/text are not allowed")
        return self

    @classmethod
    def from_dict(cls, value):
        # JSON arrays -> immutable tuples, without coercing strings/bools to numbers.
        return cls.model_validate_json(json.dumps(value, allow_nan=False))

    def to_dict(self) -> dict:
        return self.model_dump(mode="json")


class Hypothesis(Frozen):
    hypothesis_id: Text
    name: Text
    description: Text
    prior: Probability
    evidence_ref: Text


class EvidencePolicy(Frozen):
    version: Text
    validation_status: Status
    data_scope: Scope
    accepted: bool
    evidence_ref: Text
    min_observations: int = Field(ge=2)
    min_independent_families: int = Field(ge=2)
    min_supporting_families: int = Field(ge=1)
    likely_threshold: Probability
    qualified_threshold: Probability

    @model_validator(mode="after")
    def coherent(self):
        if self.likely_threshold > self.qualified_threshold:
            raise ValueError("Inconsistent classification thresholds")
        if self.min_observations < max(self.min_independent_families, self.min_supporting_families):
            raise ValueError("Inconsistent evidence requirements")
        return self


class Likelihood(Frozen):
    hypothesis_id: Text
    present: tuple[Probability, ...]
    absent: tuple[Probability, ...]
    validation_status: Status
    evidence_ref: Text

    @model_validator(mode="after")
    def distributions(self):
        for vector in (self.present, self.absent):
            if not vector or not math.isclose(math.fsum(vector), 1, rel_tol=0, abs_tol=1e-12):
                raise ValueError("Each conditional option distribution must sum to one")
        return self


class QuestionMapping(Frozen):
    question_version_id: Text
    content_hash: Annotated[str, Field(pattern="^[a-f0-9]{64}$")] | None
    family_id: Text
    option_ids: tuple[Text, ...]
    hypothesis_ids: tuple[Text, ...]
    likelihoods: tuple[Likelihood, ...]
    validation_status: Status
    evidence_ref: Text

    @model_validator(mode="after")
    def mapping(self):
        if self.validation_status == "VALIDATED" and self.content_hash is None:
            raise ValueError("Validated mapping requires attested content identity")
        if len(self.option_ids) < 2 or len(set(self.option_ids)) != len(self.option_ids):
            raise ValueError("Distinct observable option IDs required")
        if len(set(self.hypothesis_ids)) != len(self.hypothesis_ids):
            raise ValueError("Duplicate hypothesis mapping")
        if len({x.hypothesis_id for x in self.likelihoods}) != len(self.likelihoods):
            raise ValueError("Duplicate likelihood")
        for item in self.likelihoods:
            if item.hypothesis_id not in self.hypothesis_ids:
                raise ValueError("Likelihood requires an explicit hypothesis mapping")
            if len(item.present) != len(self.option_ids) or len(item.absent) != len(
                self.option_ids
            ):
                raise ValueError("Likelihood must cover every observable option, including correct")
        return self


class Provenance(Frozen):
    author_type: Literal["EXPERT", "RESEARCH", "SYNTHETIC"]
    producer: Text
    source_version: Text
    reference: Text


class DiagnosisModel(Frozen):
    schema_version: Literal[2]
    engine_version: Literal[ENGINE_VERSION]
    model_id: Text
    version: Text
    skill_id: Text
    scope_id: Text
    data_scope: Scope
    validation_status: Status
    evidence_ref: Text
    provenance: Provenance
    hypotheses: tuple[Hypothesis, ...]
    questions: tuple[QuestionMapping, ...]
    policy: EvidencePolicy | None

    @model_validator(mode="after")
    def structure(self):
        ids = {h.hypothesis_id for h in self.hypotheses}
        if not 1 <= len(ids) == len(self.hypotheses) <= 256:
            raise ValueError("Distinct hypotheses required within resource limits")
        if len({q.question_version_id for q in self.questions}) != len(self.questions):
            raise ValueError("Duplicate question version mapping")
        if len(self.questions) > MAX_OBSERVATIONS:
            raise ValueError("Question mapping resource limit exceeded")
        if any(set(q.hypothesis_ids) - ids for q in self.questions):
            raise ValueError("Question maps an unknown hypothesis")
        return self

    @property
    def fingerprint(self) -> str:
        return hashlib.sha256(
            json.dumps(
                self.to_dict(), sort_keys=True, separators=(",", ":"), allow_nan=False
            ).encode()
        ).hexdigest()


class Evidence(Frozen):
    item_id: Text
    question_version_id: Text
    family_id: Text
    option_id: Text


class Skip(Frozen):
    hypothesis_id: Text
    reason: Literal[
        "MISSING_MAPPING",
        "MISSING_LIKELIHOOD",
        "UNVALIDATED_MAPPING",
        "UNVALIDATED_LIKELIHOOD",
        "SAME_FAMILY",
    ]


class Observation(Frozen):
    evidence: Evidence
    updated: tuple[Text, ...]
    skipped: tuple[Skip, ...]


class HypothesisState(Frozen):
    hypothesis_id: Text
    # None is the explicit JSON representation of log(0), never NaN/Infinity JSON.
    log_probabilities: tuple[float | None, float | None]
    evidence_count: int = Field(ge=0)
    evidence: tuple[Evidence, ...]

    @model_validator(mode="after")
    def structure(self):
        logs = decode(self.log_probabilities)
        if any(x is not None and x > 0 for x in self.log_probabilities):
            raise ValueError("Log probability cannot be positive")
        if not math.isclose(logsum(logs), 0, abs_tol=TOLERANCE, rel_tol=0):
            raise ValueError("Posterior must be normalized")
        if self.evidence_count != len(self.evidence):
            raise ValueError("Evidence count mismatch")
        if len({e.family_id for e in self.evidence}) != len(self.evidence):
            raise ValueError("A family cannot supply repeated independent evidence")
        if len({e.item_id for e in self.evidence}) != len(self.evidence):
            raise ValueError("Duplicate evidence item")
        return self


class DiagnosisState(Frozen):
    schema_version: Literal[1]
    engine_version: Literal[ENGINE_VERSION]
    model_fingerprint: Text
    model_id: Text
    model_version: Text
    skill_id: Text
    scope_id: Text
    context_id: Text
    observation_count: int = Field(ge=0, le=MAX_OBSERVATIONS)
    observations: tuple[Observation, ...]
    hypotheses: tuple[HypothesisState, ...]

    @model_validator(mode="after")
    def structure(self):
        if self.observation_count != len(self.observations):
            raise ValueError("Observation count mismatch")
        if len({r.evidence.item_id for r in self.observations}) != len(self.observations):
            raise ValueError("Duplicate observation item")
        if len({h.hypothesis_id for h in self.hypotheses}) != len(self.hypotheses):
            raise ValueError("Duplicate hypothesis state")
        for hypothesis in self.hypotheses:
            expected = tuple(
                r.evidence for r in self.observations if hypothesis.hypothesis_id in r.updated
            )
            if expected != hypothesis.evidence:
                raise ValueError("Hypothesis evidence differs from observation ledger")
        return self


class UpdateResult(Frozen):
    state: DiagnosisState
    reason: Text
    updated_hypotheses: tuple[Text, ...]


class ImpossibleObservation(ValueError):
    """An observed option has zero predictive probability in an activated component."""


def logsum(pair):
    high = max(pair)
    if high == -math.inf:
        return -math.inf
    return high + math.log1p(math.exp(min(pair) - high))


def decode(logs):
    return tuple(-math.inf if x is None else x for x in logs)


def encode(logs):
    return tuple(None if x == -math.inf else x for x in logs)


def prior_logs(p):
    return (math.log(p) if p else -math.inf, math.log1p(-p) if p < 1 else -math.inf)


def bayes_logs(logs, present, absent):
    values = (
        logs[0] + (math.log(present) if present else -math.inf),
        logs[1] + (math.log(absent) if absent else -math.inf),
    )
    normalizer = logsum(values)
    if normalizer == -math.inf:
        raise ImpossibleObservation("Zero predictive probability; posterior undefined")
    return tuple(x - normalizer for x in values), normalizer


def initialize(model: DiagnosisModel, context_id: str) -> DiagnosisState:
    return DiagnosisState(
        schema_version=1,
        engine_version=ENGINE_VERSION,
        model_fingerprint=model.fingerprint,
        model_id=model.model_id,
        model_version=model.version,
        skill_id=model.skill_id,
        scope_id=model.scope_id,
        context_id=context_id,
        observation_count=0,
        observations=(),
        hypotheses=tuple(
            HypothesisState(
                hypothesis_id=h.hypothesis_id,
                log_probabilities=encode(prior_logs(h.prior)),
                evidence_count=0,
                evidence=(),
            )
            for h in model.hypotheses
        ),
    )


def compatible(model: DiagnosisModel, state: DiagnosisState, context_id: str | None = None) -> None:
    if (
        state.model_fingerprint != model.fingerprint
        or state.model_version != model.version
        or state.model_id != model.model_id
        or state.skill_id != model.skill_id
        or state.scope_id != model.scope_id
        or (context_id is not None and state.context_id != context_id)
        or tuple(h.hypothesis_id for h in state.hypotheses)
        != tuple(h.hypothesis_id for h in model.hypotheses)
    ):
        raise ValueError("Incompatible diagnosis model or context")


def components(model, state, question_version_id):
    q = next((q for q in model.questions if q.question_version_id == question_version_id), None)
    if q is None:
        return None, (), (Skip(hypothesis_id="*", reason="MISSING_MAPPING"),)
    if q.validation_status != "VALIDATED":
        return q, (), (Skip(hypothesis_id="*", reason="UNVALIDATED_MAPPING"),)
    found, skipped = [], []
    for key in q.hypothesis_ids:
        likelihood = next((x for x in q.likelihoods if x.hypothesis_id == key), None)
        posterior = next(h for h in state.hypotheses if h.hypothesis_id == key)
        reason = (
            "MISSING_LIKELIHOOD"
            if likelihood is None
            else "UNVALIDATED_LIKELIHOOD"
            if likelihood.validation_status != "VALIDATED"
            else "SAME_FAMILY"
            if any(e.family_id == q.family_id for e in posterior.evidence)
            else None
        )
        if reason:
            skipped.append(Skip(hypothesis_id=key, reason=reason))
        else:
            found.append((posterior, likelihood))
    if not q.hypothesis_ids:
        skipped.append(Skip(hypothesis_id="*", reason="MISSING_MAPPING"))
    return q, tuple(found), tuple(skipped)


def update(model: DiagnosisModel, state: DiagnosisState, evidence: Evidence) -> UpdateResult:
    compatible(model, state)
    old = next(
        (r.evidence for r in state.observations if r.evidence.item_id == evidence.item_id), None
    )
    if old is not None:
        if old != evidence:
            raise ValueError("Diagnosis evidence replay conflict")
        return UpdateResult(state=state, reason="REPLAY", updated_hypotheses=())
    if state.observation_count >= MAX_OBSERVATIONS:
        raise ValueError("Observation resource limit exceeded")
    q, supported, skipped = components(model, state, evidence.question_version_id)
    if q is not None and (
        q.family_id != evidence.family_id or evidence.option_id not in q.option_ids
    ):
        raise ValueError("Evidence does not match pinned question mapping")
    updated, posteriors = [], {h.hypothesis_id: h for h in state.hypotheses}
    for posterior, likelihood in supported:
        position = q.option_ids.index(evidence.option_id)
        logs, _ = bayes_logs(
            decode(posterior.log_probabilities),
            likelihood.present[position],
            likelihood.absent[position],
        )
        value = HypothesisState(
            hypothesis_id=posterior.hypothesis_id,
            log_probabilities=encode(logs),
            evidence_count=posterior.evidence_count + 1,
            evidence=posterior.evidence + (evidence,),
        )
        updated.append(posterior.hypothesis_id)
        posteriors[posterior.hypothesis_id] = value
    observation = Observation(evidence=evidence, updated=tuple(updated), skipped=skipped)
    result = DiagnosisState(
        **(
            state.model_dump()
            | {
                "observation_count": state.observation_count + 1,
                "observations": state.observations + (observation,),
                "hypotheses": tuple(posteriors[h.hypothesis_id] for h in state.hypotheses),
            }
        )
    )
    reason = "PARTIAL" if updated and skipped else "UPDATED" if updated else skipped[0].reason
    return UpdateResult(state=result, reason=reason, updated_hypotheses=tuple(updated))


def restore(raw: dict, model: DiagnosisModel, *, context_id: str) -> DiagnosisState:
    state = DiagnosisState.from_dict(raw)
    compatible(model, state, context_id)
    # Independently fold the ledger in O(observations * hypotheses), not recursive state updates.
    logs = {h.hypothesis_id: prior_logs(h.prior) for h in model.hypotheses}
    families = {h.hypothesis_id: set() for h in model.hypotheses}
    question_lookup = {q.question_version_id: q for q in model.questions}
    for record in state.observations:
        e = record.evidence
        q = question_lookup.get(e.question_version_id)
        if q is not None and (q.family_id != e.family_id or e.option_id not in q.option_ids):
            raise ValueError("Corrupt observation mapping")
        expected_updated, expected_skipped = [], []
        if q is None:
            expected_skipped.append(Skip(hypothesis_id="*", reason="MISSING_MAPPING"))
        elif q.validation_status != "VALIDATED":
            expected_skipped.append(Skip(hypothesis_id="*", reason="UNVALIDATED_MAPPING"))
        else:
            for key in q.hypothesis_ids:
                likelihood = next((x for x in q.likelihoods if x.hypothesis_id == key), None)
                reason = (
                    "MISSING_LIKELIHOOD"
                    if likelihood is None
                    else "UNVALIDATED_LIKELIHOOD"
                    if likelihood.validation_status != "VALIDATED"
                    else "SAME_FAMILY"
                    if e.family_id in families[key]
                    else None
                )
                if reason:
                    expected_skipped.append(Skip(hypothesis_id=key, reason=reason))
                else:
                    expected_updated.append(key)
            if not q.hypothesis_ids:
                expected_skipped.append(Skip(hypothesis_id="*", reason="MISSING_MAPPING"))
        if record.updated != tuple(expected_updated) or record.skipped != tuple(expected_skipped):
            raise ValueError("Observation outcome differs from pinned model/ledger")
        for key in record.updated:
            likelihood = (
                next((x for x in q.likelihoods if x.hypothesis_id == key), None) if q else None
            )
            if (
                likelihood is None
                or likelihood.validation_status != "VALIDATED"
                or q.validation_status != "VALIDATED"
                or e.family_id in families.get(key, set())
            ):
                raise ValueError("Corrupt independent evidence ledger")
            index = q.option_ids.index(e.option_id)
            logs[key], _ = bayes_logs(
                logs[key], likelihood.present[index], likelihood.absent[index]
            )
            families[key].add(e.family_id)
    for h in state.hypotheses:
        for actual, expected in zip(
            decode(h.log_probabilities), logs[h.hypothesis_id], strict=True
        ):
            if actual != expected and not math.isclose(
                actual, expected, abs_tol=TOLERANCE, rel_tol=0
            ):
                raise ValueError("Posterior differs from evidence ledger")
    return state


def binary_entropy(p: float) -> float:
    if (
        isinstance(p, bool)
        or not isinstance(p, (int, float))
        or not math.isfinite(p)
        or not 0 <= p <= 1
    ):
        raise ValueError("Finite probability required")
    return -sum(x * math.log2(x) for x in (p, 1 - p) if x)


def entropy_logs(logs):
    return -math.fsum(math.exp(x) * x / math.log(2) for x in logs if x != -math.inf)


def information_gains(model: DiagnosisModel, state: DiagnosisState, question_version_id: str):
    compatible(model, state)
    q, supported, _ = components(model, state, question_version_id)
    gains = []
    for posterior, likelihood in supported:
        logs = decode(posterior.log_probabilities)
        expected = []
        for a, c in zip(likelihood.present, likelihood.absent, strict=True):
            try:
                updated, predictive_log = bayes_logs(logs, a, c)
            except ImpossibleObservation:
                continue  # Zero-probability options contribute exactly zero to the expectation.
            expected.append(math.exp(predictive_log) * entropy_logs(updated))
        value = entropy_logs(logs) - math.fsum(expected)
        if value < -TOLERANCE or value > 1 + TOLERANCE:
            raise ArithmeticError("Information gain outside numerical tolerance")
        gains.append((posterior.hypothesis_id, min(1.0, max(0.0, value))))
    return tuple(gains)


def expected_information_gain(
    model: DiagnosisModel, state: DiagnosisState, question_version_id: str
) -> float:
    return max(
        (gain for _, gain in information_gains(model, state, question_version_id)), default=0.0
    )


def summarize(model: DiagnosisModel, state: DiagnosisState) -> dict:
    compatible(model, state)
    rows = []
    for posterior in state.hypotheses:
        supporting = 0
        for e in posterior.evidence:
            q = next(q for q in model.questions if q.question_version_id == e.question_version_id)
            likelihood = next(
                x for x in q.likelihoods if x.hypothesis_id == posterior.hypothesis_id
            )
            i = q.option_ids.index(e.option_id)
            supporting += int(likelihood.present[i] > likelihood.absent[i])
        probability = math.exp(decode(posterior.log_probabilities)[0])
        policy = model.policy
        enough = bool(
            policy
            and posterior.evidence_count >= policy.min_observations
            and len({e.family_id for e in posterior.evidence}) >= policy.min_independent_families
            and supporting >= policy.min_supporting_families
        )
        likely = bool(enough and probability >= policy.likely_threshold)
        qualified = bool(
            likely
            and probability >= policy.qualified_threshold
            and policy.accepted
            and policy.validation_status == "VALIDATED"
            and policy.data_scope == "OPERATIONAL"
            and model.validation_status == "VALIDATED"
            and model.data_scope == "OPERATIONAL"
        )
        label = (
            "NO_EVIDENCE"
            if not posterior.evidence_count
            else "QUALIFIED"
            if qualified
            else "LIKELY"
            if likely
            else "INSUFFICIENT"
        )
        rows.append(
            {
                "hypothesis_id": posterior.hypothesis_id,
                "probability": probability,
                "evidence_count": posterior.evidence_count,
                "independent_family_count": len(posterior.evidence),
                "supporting_family_count": supporting,
                "status": label,
                "publication_eligible": qualified,
            }
        )
    return {
        "hypotheses": rows,
        "outside_hypotheses": "UNQUANTIFIED_NONEXHAUSTIVE",
        "interpretation": "Separate binary marginals; not a joint or exhaustive cause distribution",
    }

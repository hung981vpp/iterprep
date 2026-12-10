"""Independent mathematical reference and adversarial immutable-state cases."""

import json
import math
import sys
from copy import deepcopy
from fractions import Fraction
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from app.diagnosis.engine import (  # noqa: E402
    DiagnosisModel,
    Evidence,
    ImpossibleObservation,
    binary_entropy,
    expected_information_gain,
    information_gains,
    initialize,
    restore,
    summarize,
    update,
)
from research.simulation.diagnosis_synthetic import synthetic_model  # noqa: E402


def evidence(model, index, option="B", item=None):
    q = model.questions[index]
    return Evidence(
        item_id=item or f"synthetic-item-{index}",
        question_version_id=q.question_version_id,
        family_id=q.family_id,
        option_id=option,
    )


def probability(state, index=0):
    return (
        math.exp(state.hypotheses[index].log_probabilities[0])
        if state.hypotheses[index].log_probabilities[0] is not None
        else 0.0
    )


def reference_entropy(p):
    # Independent Fraction probabilities -> explicit Shannon formula, no engine calls.
    return -sum(float(x) * math.log(float(x), 2) for x in (p, 1 - p) if x)


def test_golden_fraction_bayes_and_independent_entropy_gain():
    model = synthetic_model()
    state = initialize(model, "learner-a:session-1")
    p = Fraction(1, 5)
    golden = [Fraction(3, 5), Fraction(9, 10), Fraction(4, 5)]
    for i, option in enumerate(("B", "B", "A")):
        a, c = (
            (Fraction(3, 5), Fraction(1, 10))
            if option == "B"
            else (Fraction(2, 5), Fraction(9, 10))
        )
        p = a * p / (a * p + c * (1 - p))
        assert p == golden[i]
        state = update(model, state, evidence(model, i, option)).state
        assert probability(state) == pytest.approx(float(p), abs=1e-12)
        logs = state.hypotheses[0].log_probabilities
        assert sum(math.exp(x) if x is not None else 0 for x in logs) == pytest.approx(1, abs=1e-12)
    prior = Fraction(1, 5)
    predictive = (Fraction(4, 5), Fraction(1, 5))
    post = (Fraction(1, 10), Fraction(3, 5))
    expected = reference_entropy(prior) - sum(
        float(w) * reference_entropy(p) for w, p in zip(predictive, post, strict=True)
    )
    assert expected_information_gain(
        model, initialize(model, "ig"), model.questions[0].question_version_id
    ) == pytest.approx(expected, abs=1e-12)


@pytest.mark.parametrize("prior", [0.0, 0.2, 0.8, 1.0])
def test_valid_priors_zero_mass_and_json_roundtrip(prior):
    model = synthetic_model(prior=prior)
    state = initialize(model, "context")
    assert probability(state) == pytest.approx(prior)
    serialized = json.loads(json.dumps(state.to_dict(), allow_nan=False))
    assert restore(serialized, model, context_id="context") == state
    assert binary_entropy(prior) == pytest.approx(
        reference_entropy(Fraction(str(prior))), abs=1e-12
    )


@pytest.mark.parametrize("bad", [float("nan"), float("inf"), -0.1, 1.1, "0.2", True])
def test_invalid_prior_and_entropy_inputs_rejected(bad):
    with pytest.raises(ValueError):
        synthetic_model(prior=bad)
    with pytest.raises(ValueError):
        binary_entropy(bad)


@pytest.mark.parametrize(
    "bad",
    [[-0.1, 1.1], [0.5, 0.6], [float("nan"), 0.5], [float("inf"), 0.5], [1.0], [], [True, False]],
)
def test_invalid_likelihoods_rejected(bad):
    raw = synthetic_model().to_dict()
    raw["questions"][0]["likelihoods"][0]["present"] = bad
    with pytest.raises(ValueError):
        DiagnosisModel.from_dict(raw)


@pytest.mark.parametrize(
    "case", ["hypothesis", "question", "option", "unknown_hypothesis", "version", "missing_field"]
)
def test_invalid_model_identity_or_mapping(case):
    raw = synthetic_model().to_dict()
    if case == "hypothesis":
        raw["hypotheses"].append(raw["hypotheses"][0])
    if case == "question":
        raw["questions"].append(raw["questions"][0])
    if case == "option":
        raw["questions"][0]["option_ids"] = ["A", "A"]
    if case == "unknown_hypothesis":
        raw["questions"][0]["hypothesis_ids"] = ["unknown"]
    if case == "version":
        raw["engine_version"] = "unsupported"
    if case == "missing_field":
        raw["hypotheses"][0].pop("prior")
    with pytest.raises(ValueError):
        DiagnosisModel.from_dict(raw)


def test_uninformative_likelihood_preserves_prior_and_has_zero_gain():
    model = synthetic_model(present=(0.6, 0.4), absent=(0.6, 0.4), prior=0.9)
    state = initialize(model, "context")
    initial = state.to_dict()
    assert expected_information_gain(
        model, state, model.questions[0].question_version_id
    ) == pytest.approx(0, abs=1e-12)
    assert state.to_dict() == initial
    for i in range(3):
        state = update(model, state, evidence(model, i)).state
    assert probability(state) == pytest.approx(0.9, abs=1e-12)
    assert summarize(model, state)["hypotheses"][0]["status"] == "INSUFFICIENT"


def test_zero_predictive_observation_fails_atomically_but_ig_skips_zero_mass():
    model = synthetic_model(present=(1.0, 0.0), absent=(1.0, 0.0))
    state = initialize(model, "context")
    before = state.to_dict()
    assert expected_information_gain(model, state, model.questions[0].question_version_id) == 0
    with pytest.raises(ImpossibleObservation):
        update(model, state, evidence(model, 0, "B"))
    assert state.to_dict() == before
    assert update(model, state, evidence(model, 0, "A")).state.hypotheses[0].evidence_count == 1


def test_one_wrong_answer_is_insufficient_even_with_probability_one():
    model = synthetic_model(present=(0.0, 1.0), absent=(1.0, 0.0))
    state = update(model, initialize(model, "context"), evidence(model, 0)).state
    assert probability(state) == 1
    report = summarize(model, state)
    assert report["hypotheses"][0]["status"] == "INSUFFICIENT"
    assert not report["hypotheses"][0]["publication_eligible"]
    assert report["outside_hypotheses"] == "UNQUANTIFIED_NONEXHAUSTIVE"


def test_missing_mapping_likelihood_and_unvalidated_candidates_are_distinct():
    model = synthetic_model()
    state = initialize(model, "context")
    missing = update(
        model,
        state,
        Evidence(
            item_id="unknown",
            question_version_id="outside",
            family_id="outside-family",
            option_id="valid-backend-option",
        ),
    )
    assert missing.reason == "MISSING_MAPPING" and missing.state.hypotheses[0].evidence_count == 0
    assert missing.state.observation_count == 1
    assert restore(missing.state.to_dict(), model, context_id="context") == missing.state
    for case, reason in [
        ("missing", "MISSING_LIKELIHOOD"),
        ("mapping", "UNVALIDATED_MAPPING"),
        ("likelihood", "UNVALIDATED_LIKELIHOOD"),
    ]:
        raw = model.to_dict()
        if case == "missing":
            raw["questions"][0]["likelihoods"] = []
        if case == "mapping":
            raw["questions"][0]["validation_status"] = "CANDIDATE"
        if case == "likelihood":
            raw["questions"][0]["likelihoods"][0]["validation_status"] = "CANDIDATE"
        partial = DiagnosisModel.from_dict(raw)
        result = update(partial, initialize(partial, "context"), evidence(partial, 0))
        assert result.reason == reason and result.state.hypotheses[0].evidence_count == 0
        assert (
            expected_information_gain(
                partial, result.state, partial.questions[0].question_version_id
            )
            == 0
        )
        assert restore(result.state.to_dict(), partial, context_id="context") == result.state


def test_replay_conflict_and_family_deduplication():
    model = synthetic_model(family_ids=["same-family"] * 8)
    state = initialize(model, "context")
    first = update(model, state, evidence(model, 0)).state
    assert update(model, first, evidence(model, 0)).reason == "REPLAY"
    assert update(model, first, evidence(model, 0)).state == first
    with pytest.raises(ValueError, match="replay conflict"):
        update(model, first, evidence(model, 0, "A"))
    variant = update(model, first, evidence(model, 1, "A"))
    assert variant.reason == "SAME_FAMILY" and probability(variant.state) == probability(first)
    assert variant.state.observation_count == 2 and variant.state.hypotheses[0].evidence_count == 1
    assert (
        expected_information_gain(model, variant.state, model.questions[2].question_version_id) == 0
    )
    assert restore(variant.state.to_dict(), model, context_id="context") == variant.state


def test_multiple_hypotheses_can_coexist_and_use_family_evidence_independently():
    raw = synthetic_model().to_dict()
    second = deepcopy(raw["hypotheses"][0])
    second.update(hypothesis_id="synthetic-h2", prior=0.3)
    raw["hypotheses"].append(second)
    for q in raw["questions"]:
        likelihood = deepcopy(q["likelihoods"][0])
        likelihood["hypothesis_id"] = "synthetic-h2"
        q["hypothesis_ids"].append("synthetic-h2")
        q["likelihoods"].append(likelihood)
    model = DiagnosisModel.from_dict(raw)
    state = update(model, initialize(model, "ctx"), evidence(model, 0)).state
    assert (
        probability(state) + probability(state, 1) > 1
    )  # Marginals, not mutually exclusive categories.
    gains = information_gains(model, state, model.questions[1].question_version_id)
    assert expected_information_gain(model, state, model.questions[1].question_version_id) == max(
        g for _, g in gains
    )
    assert len(gains) == 2
    # One family used by H1 does not suppress a new H2 observation from that family.
    raw["questions"][0]["hypothesis_ids"] = ["synthetic-h1"]
    raw["questions"][0]["likelihoods"] = raw["questions"][0]["likelihoods"][:1]
    raw["questions"][1]["family_id"] = raw["questions"][0]["family_id"]
    model = DiagnosisModel.from_dict(raw)
    first = update(model, initialize(model, "ctx"), evidence(model, 0)).state
    result = update(model, first, evidence(model, 1))
    assert result.reason == "PARTIAL" and result.updated_hypotheses == ("synthetic-h2",)
    assert [h.evidence_count for h in result.state.hypotheses] == [1, 1]


def test_context_skill_and_scope_states_are_independent_and_immutable():
    model = synthetic_model()
    a, b = initialize(model, "learner-a"), initialize(model, "learner-b")
    changed = update(model, a, evidence(model, 0)).state
    assert a.observation_count == b.observation_count == 0 and changed.observation_count == 1
    assert a.to_dict() == initialize(model, "learner-a").to_dict()
    with pytest.raises(ValueError):
        restore(changed.to_dict(), model, context_id="learner-b")
    with pytest.raises(ValueError):
        a.context_id = "changed"
    for key in ("skill_id", "scope_id", "version"):
        raw = model.to_dict()
        raw[key] = "different"
        with pytest.raises(ValueError):
            restore(changed.to_dict(), DiagnosisModel.from_dict(raw), context_id="learner-a")


@pytest.mark.parametrize(
    "case", ["count", "logs", "fingerprint", "ledger", "outcome", "unknown", "nan"]
)
def test_restore_rejects_corrupt_state(case):
    model = synthetic_model()
    state = update(model, initialize(model, "ctx"), evidence(model, 0)).state
    raw = state.to_dict()
    if case == "count":
        raw["hypotheses"][0]["evidence_count"] = 2
    if case == "logs":
        raw["hypotheses"][0]["log_probabilities"] = [math.log(0.2), math.log(0.8)]
    if case == "fingerprint":
        raw["model_fingerprint"] = "0" * 64
    if case == "ledger":
        raw["observations"][0]["evidence"]["family_id"] = "forged"
    if case == "outcome":
        raw["observations"][0]["updated"] = []
        raw["hypotheses"][0]["evidence"] = []
        raw["hypotheses"][0]["evidence_count"] = 0
        raw["hypotheses"][0]["log_probabilities"] = [math.log(0.2), math.log(0.8)]
    if case == "unknown":
        raw["extra"] = True
    if case == "nan":
        raw["hypotheses"][0]["log_probabilities"] = [float("nan"), 0]
    with pytest.raises(ValueError):
        restore(raw, model, context_id="ctx")


def test_long_chain_recovers_after_probability_underflows_without_losing_log_evidence():
    count = 1000
    raw = synthetic_model(items=count, prior=0.5).to_dict()
    for i, q in enumerate(raw["questions"]):
        q["likelihoods"][0]["present"] = [1 - 1e-6, 1e-6] if i < count // 2 else [0.5, 0.5]
        q["likelihoods"][0]["absent"] = [0.5, 0.5] if i < count // 2 else [1 - 1e-6, 1e-6]
    model = DiagnosisModel.from_dict(raw)
    state = initialize(model, "long")
    for i in range(count):
        state = update(model, state, evidence(model, i)).state
        if i == count // 2 - 1:
            assert probability(state) == 0 and math.isfinite(
                state.hypotheses[0].log_probabilities[0]
            )
    assert probability(state) == pytest.approx(0.5, abs=1e-9)
    assert state.hypotheses[0].evidence_count == count
    assert restore(state.to_dict(), model, context_id="long") == state


def test_no_policy_or_research_policy_cannot_create_official_conclusion():
    raw = synthetic_model().to_dict()
    raw["policy"] = None
    model = DiagnosisModel.from_dict(raw)
    state = initialize(model, "ctx")
    for i in range(5):
        state = update(model, state, evidence(model, i)).state
    assert probability(state) > 0.99
    assert summarize(model, state)["hypotheses"][0]["status"] == "INSUFFICIENT"
    model = synthetic_model()
    state = initialize(model, "ctx")
    for i in range(5):
        state = update(model, state, evidence(model, i)).state
    row = summarize(model, state)["hypotheses"][0]
    assert row["status"] == "LIKELY" and not row["publication_eligible"]


def test_qualified_branch_requires_explicit_validated_policy_and_multiple_families():
    raw = synthetic_model().to_dict()
    raw["data_scope"] = "OPERATIONAL"
    raw["policy"].update(data_scope="OPERATIONAL", accepted=True, validation_status="VALIDATED")
    model = DiagnosisModel.from_dict(raw)
    state = initialize(model, "isolated-synthetic-positive")
    assert summarize(model, state)["hypotheses"][0]["status"] == "NO_EVIDENCE"
    for i in range(3):
        state = update(model, state, evidence(model, i)).state
    row = summarize(model, state)["hypotheses"][0]
    assert row["status"] == "QUALIFIED" and row["publication_eligible"]


def test_zero_one_entropy_and_unsupported_gain_are_exact_and_nonmutating():
    assert binary_entropy(0) == binary_entropy(1) == 0
    assert binary_entropy(0.5) == 1
    model = synthetic_model()
    state = initialize(model, "unsupported")
    before = state.to_dict()
    assert expected_information_gain(model, state, "not-mapped") == 0
    assert information_gains(model, state, "not-mapped") == ()
    assert state.to_dict() == before


def test_correct_option_is_not_an_absence_of_misconception_assertion():
    model = synthetic_model()
    after = update(model, initialize(model, "correct"), evidence(model, 0, "A")).state
    assert 0 < probability(after) < model.hypotheses[0].prior
    assert probability(after) == pytest.approx(0.1, abs=1e-12)


def test_update_order_invariant_for_independent_families_and_model_owns_no_joint_prior():
    model = synthetic_model()
    a, b = initialize(model, "context"), initialize(model, "context")
    for i in [0, 1, 2]:
        a = update(model, a, evidence(model, i, "B" if i < 2 else "A")).state
    for i in [2, 0, 1]:
        b = update(model, b, evidence(model, i, "B" if i < 2 else "A")).state
    assert probability(a) == pytest.approx(probability(b), abs=1e-12)
    assert a.hypotheses[0].evidence_count == b.hypotheses[0].evidence_count == 3


def test_tiny_probability_entropy_and_predictive_gain_remain_finite():
    model = synthetic_model(prior=1e-300, present=(1e-300, 1.0), absent=(1.0, 1e-300))
    state = initialize(model, "tiny")
    gain = expected_information_gain(model, state, model.questions[0].question_version_id)
    assert math.isfinite(gain) and 0 <= gain <= 1
    after = update(model, state, evidence(model, 0, "B")).state
    assert probability(after) == pytest.approx(0.5, abs=1e-12)

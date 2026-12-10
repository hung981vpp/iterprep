"""Independent score goldens and adversarial, non-mutating selector contracts."""

import math
import sys
from copy import deepcopy
from dataclasses import replace
from fractions import Fraction
from pathlib import Path

import numpy as np
import pytest
from scipy.integrate import quad

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from app.assessment.adaptive import (  # noqa: E402
    AdaptivePolicy,
    Context,
    Weights,
    feasible,
    score_components,
    select,
    weighted_sum,
)
from app.assessment.psychometrics import EAPConfig, initialize, update  # noqa: E402
from app.diagnosis import engine as bayes  # noqa: E402
from research.simulation.gacat_synthetic import bank, models, policy  # noqa: E402


def setup(strategy="GACAT_V1", *, diagnosis=True):
    rows = bank(per_skill=4)
    ms = models(rows) if diagnosis else ()
    context = Context(
        context_id="SYNTHETIC-session",
        issuance_index=1,
        remaining=6,
        posteriors={k: initialize(EAPConfig(scale_key="SYNTHETIC-gacat")) for k in ("s0", "s1")},
        counts={"s0": 0, "s1": 0},
        targets={"s0": 2, "s1": 2},
        role_weights={"s0": 0.75, "s1": 0.25},
        config_fingerprint="test-config",
        scope_fingerprint="test-scope",
        models=ms,
        diagnosis_states=tuple(bayes.initialize(m, "SYNTHETIC-session") for m in ms),
        model_scope_fingerprint="SYNTHETIC-scope" if ms else None,
    )
    return rows, context, policy(strategy)


def entropy(p):
    return -sum(float(x) * math.log2(float(x)) for x in (p, 1 - p) if x)


def test_independent_component_goldens_and_system_design_weighted_examples():
    rows, ctx, _ = setup()
    q = rows[0]
    values, missing = score_components(q, ctx)

    def density(t):
        return math.exp(-t * t / 2)

    # Independent continuous numerical integration, not the production grid formula.
    expected = (
        4
        * quad(
            lambda t: density(t) * math.exp(t - q["b"]) / (1 + math.exp(t - q["b"])) ** 2,
            -5,
            5,
            epsabs=1e-12,
        )[0]
        / quad(density, -5, 5)[0]
    )
    assert values["I"] == pytest.approx(expected, abs=2e-7)
    prior = Fraction(3, 10)
    pairs = [
        (Fraction(1, 2), Fraction(1, 2)),
        (Fraction(11, 40), Fraction(9, 40)),
        (Fraction(9, 40), Fraction(11, 40)),
    ]
    expected_gain = entropy(prior)
    for yes, no in pairs:
        predictive = prior * yes + (1 - prior) * no
        expected_gain -= float(predictive) * entropy(prior * yes / predictive)
    assert values["G"] == pytest.approx(expected_gain, abs=1e-12)
    assert values["R"] == 1 and values["C"] == 1 and missing is None
    w = Weights(alpha=0.4, beta=0.3, gamma=0.2, delta=0.1)
    assert weighted_sum({"I": 0.72, "G": 0.4, "R": 1.0, "C": 0.5}, w)[0] == pytest.approx(
        0.658, abs=1e-15
    )
    assert weighted_sum({"C": 1.0, "R": 0.6, "G": 0.0, "I": 0.9}, w)[0] == pytest.approx(
        0.580, abs=1e-15
    )


@pytest.mark.parametrize("strategy", ["RANDOM_V1", "RULE_BASED_V1", "IRT_CAT_V1", "GACAT_V1"])
def test_order_independence_replay_restore_no_mutation_and_score_domain(strategy):
    rows, context, p = setup(strategy)
    before = deepcopy(context)
    decision = select(rows, context, p)
    assert decision == select(
        list(reversed(rows)), context, AdaptivePolicy.model_validate_json(p.model_dump_json())
    )
    assert decision.candidate is not None and context == before
    assert 0 <= decision.trace["final_score"] <= 1
    assert all(0 <= v <= 1 and math.isfinite(v) for v in decision.trace["components"].values())
    assert decision.trace["method"] == strategy
    assert decision.trace["candidate_count"] == 8


@pytest.mark.parametrize("bad", [float("nan"), float("inf"), -0.1, 1.1, True, ".4"])
def test_weights_reject_invalid_types_and_values(bad):
    with pytest.raises(ValueError):
        Weights(alpha=bad, beta=0.3, gamma=0.2, delta=0.1)


def test_weight_sum_zero_terms_ties_and_missing_diagnosis_are_explicit():
    with pytest.raises(ValueError):
        Weights(alpha=0.4, beta=0.3, gamma=0.2, delta=0.2)
    rows, c, p = setup(diagnosis=False)
    raw = p.model_dump()
    raw["weights"] = {"alpha": 0.0, "beta": 0.0, "gamma": 1.0, "delta": 0.0}
    p = AdaptivePolicy.model_validate(raw)
    selected = select(rows, c, p)
    assert selected.trace["missing_diagnosis_reason"] == "NO_APPLICABLE_MODEL"
    assert selected.trace["components"]["G"] == 0
    assert selected.trace["contributions"] == {"I": 0.0, "G": 0.0, "R": 1.0, "C": 0.0}
    assert selected.candidate["question_version_id"] == min(
        q["question_version_id"] for q in rows if q["skill_id"] == "s0"
    )


@pytest.mark.parametrize(
    "field,bad", [("b", float("nan")), ("b", float("inf")), ("content_hash", "wrong")]
)
def test_corrupt_content_or_numeric_candidate_fails_even_with_zero_diagnosis_weight(field, bad):
    rows, c, p = setup()
    rows[0][field] = bad
    raw = p.model_dump()
    raw["weights"] = {"alpha": 1.0, "beta": 0.0, "gamma": 0.0, "delta": 0.0}
    with pytest.raises(ValueError):
        select(rows, c, AdaptivePolicy.model_validate(raw))


def test_wrong_model_fingerprint_and_context_block_scoring():
    rows, c, p = setup()
    state = c.diagnosis_states[0].model_copy(update={"model_fingerprint": "wrong"})
    with pytest.raises(ValueError):
        select(rows, replace(c, diagnosis_states=(state, *c.diagnosis_states[1:])), p)
    with pytest.raises(ValueError):
        select(rows, replace(c, context_id="other learner"), p)


def test_same_family_diagnosis_not_counted_again():
    rows, c, p = setup()
    m = c.models[0]
    q = m.questions[0]
    state = bayes.update(
        m,
        c.diagnosis_states[0],
        bayes.Evidence(
            item_id="one",
            question_version_id=q.question_version_id,
            family_id=q.family_id,
            option_id="B",
        ),
    ).state
    c = replace(c, diagnosis_states=(state, *c.diagnosis_states[1:]))
    candidate = next(x for x in rows if x["question_version_id"] == q.question_version_id)
    values, reason = score_components(candidate, c)
    assert values["G"] == 0 and reason == "SAME_FAMILY"


def test_hard_coverage_feasibility_is_independent_of_bonus_and_family_variants():
    rows, c, p = setup()
    # One slot remains, skill s1 still lacks one answer: even zero coverage bonus cannot skip it.
    counts = {"s0": 2, "s1": 1}
    pool, trace = feasible(rows, counts, c.targets, 1)
    assert pool and {q["skill_id"] for q in pool} == {"s1"}
    assert trace["deficits"] == {"s0": 0, "s1": 1}
    assert feasible(rows, {"s0": 0, "s1": 0}, c.targets, 3)[0] == []
    s0 = [q for q in rows if q["skill_id"] == "s0"]
    assert feasible(s0, counts, c.targets, 1)[0] == []
    variants = [dict(rows[0], question_version_id="variant"), rows[0]]
    assert feasible(variants, {"s0": 0}, {"s0": 2}, 2)[0] == []
    assert select([], c, p).stop_reason == "NO_ELIGIBLE_ITEMS"
    assert select(s0, c, p).stop_reason == "COVERAGE_LIMIT"


def test_rule_staircase_follows_correctness_and_history_is_server_bound():
    rows, c, p = setup("RULE_BASED_V1", diagnosis=False)
    ps = {k: update(c.posteriors[k], 0, True) for k in c.posteriors}
    c = replace(c, posteriors=ps, counts={"s0": 1, "s1": 1}, history=(("s0", True), ("s1", True)))
    chosen = select(rows, c, p).candidate
    skill = chosen["skill_id"]
    assert abs(chosen["b"] - 0.5) == min(abs(q["b"] - 0.5) for q in rows if q["skill_id"] == skill)
    with pytest.raises(ValueError):
        select(rows, replace(c, history=(("s0", False),)), p)


@pytest.mark.parametrize(
    "key",
    [
        "weights",
        "coverage",
        "random_seed",
        "rule_initial_b",
        "rule_step",
        "normalization",
        "version",
    ],
)
def test_explicit_policy_fields_and_strategy_mismatch_rejected(key):
    raw = policy().model_dump()
    raw.pop(key)
    with pytest.raises(ValueError):
        AdaptivePolicy.model_validate(raw)


def test_random_seed_changes_rank_and_no_database_order_bias():
    rows, c, p = setup("RANDOM_V1", diagnosis=False)
    choices = [
        select(rows, c, policy("RANDOM_V1", seed=str(i))).candidate["question_version_id"]
        for i in range(32)
    ]
    assert len(set(choices)) >= 5
    assert np.isfinite([select(rows, c, p).trace["final_score"]]).all()

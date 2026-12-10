import json
from dataclasses import FrozenInstanceError, replace

import numpy as np
import pytest
from scipy.special import logsumexp

from app.assessment.psychometrics import (
    EAPConfig,
    MultiSkillState,
    PosteriorState,
    build_grid,
    distribution_moments,
    estimate,
    expected_information,
    initialize,
    item_information,
    rasch_probability,
    update,
)


def test_rasch_symmetry_monotonicity_bounds_and_information():
    grid = np.linspace(-1000, 1000, 4001)
    p = rasch_probability(grid, 0)
    assert np.all((p >= 0) & (p <= 1)) and np.all(np.diff(p) >= 0)
    assert np.all(np.diff(rasch_probability(0, grid)) <= 0)
    info = item_information(grid, 0)
    assert np.all((info >= 0) & (info <= 0.25)) and info.max() == 0.25
    assert rasch_probability(3, 3) == 0.5 and item_information(3, 3) == 0.25
    assert item_information(40, 0) > 0  # Avoid cancellation in 1-P.
    assert rasch_probability(1e300, 0) == 1 and rasch_probability(-1e300, 0) == 0
    with pytest.raises(ValueError):
        rasch_probability(1e308, -1e308)
    assert rasch_probability(np.array([[-1], [1]]), np.array([-1, 0, 1])).shape == (2, 3)


@pytest.mark.parametrize("bad", [float("nan"), float("inf"), -float("inf"), "1", True, None, 1j])
def test_rasch_rejects_invalid_types_and_nonfinite_inputs(bad):
    for fn in [rasch_probability, item_information]:
        with pytest.raises((TypeError, ValueError)):
            fn(bad, 0)
        with pytest.raises((TypeError, ValueError)):
            fn(0, bad)


@pytest.mark.parametrize(
    "kwargs",
    [
        {"grid_step": 0},
        {"grid_step": -1},
        {"grid_min": 5},
        {"grid_max": -5},
        {"grid_step": 0.03},
        {"grid_step": 1e-10},
        {"prior_sd": 0},
        {"prior_sd": -1},
        {"prior_mean": float("nan")},
        {"prior_sd": float("inf")},
        {"grid_min": "-5"},
        {"quadrature": "unknown"},
        {"scale_key": ""},
        {"grid_step": True},
        {"prior_sd": 1e-308},
    ],
)
def test_config_validation(kwargs):
    with pytest.raises((TypeError, ValueError)):
        EAPConfig(**kwargs)


def test_default_prior_is_normalized_symmetric_and_not_a_measured_ability():
    state = initialize()
    assert state.config.point_count == 201
    assert build_grid(state.config)[[0, -1]].tolist() == [-5, 5]
    assert abs(logsumexp(state.log_weights)) < 1e-14
    mean, var, sd = distribution_moments(state)
    assert abs(mean) < 1e-14 and 0.999 < var < 1 and sd == pytest.approx(var**0.5)
    assert estimate(state).eap is None and estimate(state).status == "UNMEASURED"
    assert np.allclose(state.log_weights, state.log_weights[::-1], atol=1e-13)


def test_correct_incorrect_updates_and_information():
    prior = initialize()
    up = update(prior, 0, True)
    down = update(prior, 0, 0)
    assert estimate(up).eap > 0 and estimate(down).eap < 0
    assert estimate(up).eap == pytest.approx(-estimate(down).eap)
    assert up.answered_count == down.answered_count == 1 and prior.answered_count == 0
    for state in [prior, up, down]:
        info = expected_information(state, [-1000, -2, 0, 2, 1000])
        assert np.all((info >= 0) & (info <= 0.25))
        assert 0 <= expected_information(state, 0) <= 0.25


@pytest.mark.parametrize("response", [True, False])
def test_all_correct_or_wrong_and_long_sequences_are_finite(response):
    state = initialize()
    for i in range(3000):
        state = update(state, (i % 11 - 5) / 2, response)
    result = estimate(state)
    assert state.answered_count == 3000 and np.all(np.isfinite(state.log_weights))
    assert abs(logsumexp(state.log_weights)) < 1e-12
    assert np.isfinite(result.eap) and result.variance >= 0 and result.sd >= 0
    assert (result.eap > 0) == response


def test_order_invariance_within_float64_tolerance():
    answers = [(-2, 1), (1, 0), (0.4, 1), (3, 1), (-1, 0)] * 20
    a = b = initialize()
    for difficulty, response in answers:
        a = update(a, difficulty, response)
    for difficulty, response in reversed(answers):
        b = update(b, difficulty, response)
    np.testing.assert_allclose(a.log_weights, b.log_weights, atol=2e-12, rtol=0)
    assert distribution_moments(a) == pytest.approx(distribution_moments(b), abs=1e-13)


@pytest.mark.parametrize(
    "difficulty,response",
    [
        (float("nan"), 1),
        (float("inf"), 0),
        (0, 2),
        (0, -1),
        (0, 1.0),
        (0, "1"),
        (True, 1),
        ("0", 1),
    ],
)
def test_failed_update_never_changes_input_state(difficulty, response):
    state = initialize()
    before = state.to_json()
    with pytest.raises((TypeError, ValueError)):
        update(state, difficulty, response)
    assert state.to_json() == before


def test_rare_event_at_extreme_difficulty_preserves_likelihood_tilt():
    # Analytical limiting density: N(0,1)*exp(theta) is proportional to N(1,1).
    rare_correct = update(initialize(), 1e300, 1)
    rare_wrong = update(initialize(), -1e300, 0)
    assert distribution_moments(rare_correct)[0] == pytest.approx(
        distribution_moments(initialize(EAPConfig(prior_mean=1)))[0], abs=1e-12
    )
    assert distribution_moments(rare_wrong)[0] == pytest.approx(
        -distribution_moments(rare_correct)[0], abs=1e-12
    )


def test_serialization_roundtrip_and_explicit_config_compatibility():
    state = update(initialize(), 1, 1)
    assert PosteriorState.from_json(state.to_json(), expected_config=state.config) == state
    for config in [
        replace(state.config, grid_step=0.1),
        replace(state.config, prior_sd=2),
        replace(state.config, quadrature="rectangle"),
        replace(state.config, scale_key="other"),
    ]:
        with pytest.raises(ValueError):
            PosteriorState.from_dict(state.to_dict(), expected_config=config)
    assert json.loads(state.to_json())["answered_count"] == 1


@pytest.mark.parametrize(
    "kind",
    [
        "size",
        "nan",
        "inf",
        "unnormalized",
        "count",
        "boolcount",
        "fingerprint",
        "schema",
        "engine",
        "extra",
        "zerocountwrongprior",
    ],
)
def test_invalid_serialized_posterior_is_rejected(kind):
    value = update(initialize(), 0, 1).to_dict()
    if kind == "size":
        value["log_weights"].pop()
    elif kind == "nan":
        value["log_weights"][0] = float("nan")
    elif kind == "inf":
        value["log_weights"][0] = -float("inf")
    elif kind == "unnormalized":
        value["log_weights"] = [x + 1 for x in value["log_weights"]]
    elif kind == "count":
        value["answered_count"] = -1
    elif kind == "boolcount":
        value["answered_count"] = True
    elif kind == "fingerprint":
        value["config_fingerprint"] = "tampered"
    elif kind == "schema":
        value["state_schema_version"] = 2
    elif kind == "engine":
        value["engine_version"] = "unknown"
    elif kind == "extra":
        value["extra"] = 0
    else:
        value["answered_count"] = 0
    with pytest.raises((TypeError, ValueError)):
        PosteriorState.from_dict(value)


def test_skill_and_learner_states_are_immutable_and_independent():
    first = MultiSkillState.initialize(["A", "B"])
    other = MultiSkillState.initialize(["A", "B"])
    changed = first.update_skill("A", 0, 1)
    assert changed.for_skill("A").answered_count == 1
    assert changed.for_skill("B") == first.for_skill("B") == other.for_skill("B")
    assert other.for_skill("A").answered_count == first.for_skill("A").answered_count == 0
    assert MultiSkillState.from_dict(changed.to_dict(), expected_config=EAPConfig()) == changed
    with pytest.raises(FrozenInstanceError):
        first.for_skill("A").answered_count = 99
    with pytest.raises(TypeError):
        first.for_skill("A").log_weights[0] = 0
    with pytest.raises(KeyError):
        first.update_skill("unknown", 0, 1)
    with pytest.raises(ValueError):
        MultiSkillState.initialize(["A", "A"])
    with pytest.raises(ValueError):
        MultiSkillState.initialize([])


def test_vector_input_validation_and_multiskill_json_copy():
    for invalid in [[1, True], [0, float("nan")], [1, "2"]]:
        with pytest.raises((TypeError, ValueError)):
            rasch_probability(invalid, 0)
    states = MultiSkillState.initialize(["B", "A"]).update_skill("A", 0, 1)
    assert MultiSkillState.from_json(states.to_json(), expected_config=EAPConfig()) == states
    payload = states.to_dict()
    payload["A"]["log_weights"][0] = 123
    assert states.for_skill("A").log_weights[0] != 123

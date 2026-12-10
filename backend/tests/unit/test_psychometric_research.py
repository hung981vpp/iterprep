import json
import sys
from pathlib import Path

import pytest

from app.assessment.psychometrics import (
    EAPConfig,
    PosteriorState,
    distribution_moments,
    expected_information,
    initialize,
    update,
)

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from research.simulation.quadrature_reference import reference_moments  # noqa: E402
from research.simulation.rasch_simulation import (  # noqa: E402
    Distribution,
    SimulationConfig,
    simulate,
    write_experiment,
)

GOLDEN = json.loads((ROOT / "backend/tests/fixtures/rasch_eap_golden.json").read_text())


@pytest.mark.parametrize("case", GOLDEN["cases"], ids=lambda c: c["name"])
def test_golden_adaptive_quadrature_is_independent_of_engine(case):
    # Recheck committed reference values with independent scalar quadrature, not engine output.
    reference = reference_moments(case["responses"], **case["config"])
    state = initialize(EAPConfig(**case["config"]))
    for b, response in case["responses"]:
        state = update(state, b, response)
    mean, var, sd = distribution_moments(state)
    actual = {
        "eap": mean,
        "variance": var,
        "sd": sd,
        "expected_information": expected_information(state, 0),
    }
    for key, value in actual.items():
        assert reference[key] == pytest.approx(case["reference"][key], abs=2e-11, rel=0)
        assert value == pytest.approx(reference[key], abs=case["tolerance"], rel=0)


def test_simulation_seed_reproduces_data_and_reports_without_claiming_timing(tmp_path):
    config = SimulationConfig(
        seed=42, learners=4, skills=2, items_per_skill=5, difficulty=Distribution("uniform", 0, 2)
    )
    first = write_experiment(config, tmp_path / "a")
    second = write_experiment(config, tmp_path / "b")
    assert first["deterministic_results_sha256"] == second["deterministic_results_sha256"]
    assert (tmp_path / "a/deterministic-results.json").read_bytes() == (
        tmp_path / "b/deterministic-results.json"
    ).read_bytes()
    result = json.loads((tmp_path / "a/deterministic-results.json").read_text())
    assert result["data_class"] == result["parameter_kind"] == "SYNTHETIC"
    assert result["purpose"] == "SIMULATION" and len(result["estimates"]) == 8
    assert all(r["answered_count"] == 5 for r in result["estimates"])
    assert json.loads((tmp_path / "a/runtime.json").read_text())["deterministic"] is False
    assert simulate(SimulationConfig(seed=43, learners=4, skills=2, items_per_skill=5)) != result
    with pytest.raises(ValueError):
        write_experiment(config, tmp_path / "a")


@pytest.mark.parametrize(
    "values",
    [
        {"seed": True},
        {"seed": -1},
        {"learners": 0},
        {"skills": 0},
        {"items_per_skill": 0},
        {"items_per_skill": 1.0},
    ],
)
def test_invalid_simulation_config_is_rejected(values):
    with pytest.raises(ValueError):
        SimulationConfig(**values)


def test_invalid_distribution_and_incomplete_serialized_config():
    with pytest.raises(ValueError):
        Distribution("unsupported")
    with pytest.raises(ValueError):
        Distribution(scale=float("nan"))
    state = initialize().to_dict()
    state["config"].pop("prior_sd")
    with pytest.raises(ValueError):
        PosteriorState.from_dict(state)


def test_engine_imports_without_web_database_or_ai_runtime_dependencies():
    import os
    import subprocess

    env = {**os.environ, "PYTHONPATH": str(ROOT / "backend")}
    program = (
        "import sys; import app.assessment.psychometrics; "
        "assert not any(m.split('.')[0] in {'fastapi','psycopg','supabase','openai'} "
        "for m in sys.modules)"
    )
    subprocess.run([sys.executable, "-c", program], env=env, cwd=ROOT, check=True)


def test_boundary_stress_exposes_truncation_and_grid_discretization():
    answers = [(3.0, 1)] * 100
    matched = reference_moments(answers)["eap"]
    wide = reference_moments(answers, lower=-12, upper=12)["eap"]
    values = []
    for step in [0.1, 0.025]:
        state = initialize(EAPConfig(grid_step=step))
        for b, u in answers:
            state = update(state, b, u)
        values.append(distribution_moments(state)[0])
    assert abs(values[1] - matched) < abs(values[0] - matched)
    assert abs(matched - wide) > 0.9
    # No universal default-grid accuracy claim: this stress case exceeds the eight-case golden bound.
    assert abs(values[1] - matched) > 5e-6

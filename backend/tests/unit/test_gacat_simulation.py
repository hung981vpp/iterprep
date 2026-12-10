"""Bytes-on-disk hashes, common outcomes and research fail-closed coverage."""

import hashlib
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from research.simulation.gacat_simulation import Config, run  # noqa: E402


def test_reproducible_bytes_manifest_common_outcomes_and_no_history_overwrite(tmp_path):
    config = Config(seeds=(247,), learners=2, per_skill=4, budget=4, suite="smoke")
    a, b = tmp_path / "first", tmp_path / "second"
    manifests = [run(config, out) for out in (a, b)]
    for name in ("deterministic-results.json", "estimates.csv", "metrics.csv"):
        assert (a / name).read_bytes() == (b / name).read_bytes()
        assert b"\r\n" not in (a / name).read_bytes()
    for out, manifest in zip((a, b), manifests, strict=True):
        for name, meta in manifest["artifacts"].items():
            data = (out / name).read_bytes()
            assert hashlib.sha256(data).hexdigest() == meta["sha256"]
            assert len(data) == meta["bytes"]
    with pytest.raises(FileExistsError):
        run(config, a)
    result = json.loads((a / "deterministic-results.json").read_bytes())
    assert (
        "NOT an exact matched-model" in manifests[0]["assumptions"]["likelihood_misspecification"]
    )
    observed = {}
    for path in result["paths"]:
        families = []
        for step in path["observations"]:
            key = (path["seed"], path["learner"], step["question_version_id"])
            if key in observed:
                assert observed[key] == step["option_id"]
            observed[key] = step["option_id"]
            assert step["is_correct"] == (step["option_id"] == "A")
            families.append(step["question_version_id"])
        assert len(families) == len(set(families))
    assert all(r["coverage_met"] and r["total_answered"] == 4 for r in result["estimates"])


def test_full_suite_shortage_is_unmeasured_and_all_scenarios_present(tmp_path):
    out = tmp_path / "full"
    run(Config(seeds=(247,), learners=1, per_skill=3, budget=4), out)
    data = json.loads((out / "deterministic-results.json").read_bytes())
    assert len({x["scenario"] for x in data["metrics"]}) == 11
    shortage = [r for r in data["estimates"] if r["scenario"] == "E_missing_coverage"]
    assert shortage and all(
        r["unmeasured"]
        and r["theta_hat"] is None
        and r["posterior_sd"] is None
        and r["total_answered"] == 0
        and r["stop_reason"] == "COVERAGE_LIMIT"
        for r in shortage
    )
    assert all(m["rmse"] is None for m in data["metrics"] if m["scenario"] == "E_missing_coverage")
    for experiment in data["experiments"]:
        assert experiment["policy"]["coverage"][0]["targets"] == {"s0": 2, "s1": 2}


@pytest.mark.parametrize(
    "change",
    [{"learners": 0}, {"skills": 0}, {"budget": 3}, {"seeds": (1, 1)}, {"suite": "unknown"}],
)
def test_invalid_simulation_config(change):
    with pytest.raises(ValueError):
        Config(**change).validate()

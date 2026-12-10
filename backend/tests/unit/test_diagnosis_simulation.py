import hashlib
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from research.simulation.diagnosis_simulation import run, simulate, synthetic_config  # noqa: E402


def test_seeded_simulation_matches_actual_written_hash_and_repeats(tmp_path):
    cfg = synthetic_config(learners=20, items=4)
    a = run(cfg, tmp_path / "run-a", sensitivity=True)
    b = run(cfg, tmp_path / "run-b", sensitivity=True)
    first = (tmp_path / "run-a/deterministic-results.json").read_bytes()
    second = (tmp_path / "run-b/deterministic-results.json").read_bytes()
    assert first == second and b"\r\n" not in first
    assert (
        hashlib.sha256(first).hexdigest() == a["deterministic_sha256"] == b["deterministic_sha256"]
    )
    results = json.loads(first)
    specified = results["scenarios"]["specified"]["learners"]
    for scenario in results["scenarios"].values():
        assert scenario["label"] == "SYNTHETIC/SIMULATION"
        assert [r["truth"] for r in scenario["learners"]] == [r["truth"] for r in specified]
        assert [[s["selected_option_id"] for s in r["steps"]] for r in scenario["learners"]] == [
            [s["selected_option_id"] for s in r["steps"]] for r in specified
        ]
        metrics = scenario["metrics"]
        assert metrics["decided"] + metrics["abstained"] == 20
        assert metrics["coverage"] + metrics["insufficient_evidence_rate"] == pytest.approx(1)
        assert 0 <= metrics["brier_all"] <= 1
    with pytest.raises(FileExistsError):
        run(cfg, tmp_path / "run-a")


def test_insufficient_evidence_and_repeated_family_are_not_confident_classifications():
    missing = simulate(synthetic_config(learners=10, items=1))
    assert missing["metrics"]["insufficient_evidence_rate"] == 1
    assert missing["metrics"]["precision_decided"] is None
    repeated = simulate(synthetic_config(learners=10, items=4, family_group_size=4))
    assert repeated["metrics"]["mean_independent_families"] == 1
    assert repeated["metrics"]["insufficient_evidence_rate"] == 1
    assert all(r["steps"][-1]["observation_count"] == 4 for r in repeated["learners"])
    assert all(r["steps"][-1]["update_reason"] == "SAME_FAMILY" for r in repeated["learners"])


@pytest.mark.parametrize(
    "changes",
    [
        {"learners": 0},
        {"prevalence": float("nan")},
        {"truth_present": [0.4, 0.4]},
        {"inferred_prior": -1},
        {"family_group_size": 0},
        {"minimum_families": 1},
    ],
)
def test_invalid_simulation_configuration_rejected(changes):
    with pytest.raises(ValueError):
        synthetic_config(**changes)

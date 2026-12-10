"""Reproducible SYNTHETIC/SIMULATION binary diagnosis study. No real banks or DB access."""

import argparse
import hashlib
import json
import platform
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
import pydantic
from pydantic import Field, model_validator

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT), str(ROOT / "backend")]
from app.diagnosis.engine import (  # noqa: E402
    ENGINE_VERSION,
    Evidence,
    Frozen,
    Probability,
    binary_entropy,
    initialize,
    summarize,
    update,
)
from research.simulation.diagnosis_synthetic import synthetic_model  # noqa: E402


class SimulationConfig(Frozen):
    seed: int = Field(ge=0)
    learners: int = Field(gt=0, le=100000)
    items: int = Field(gt=0, le=10000)
    prevalence: Probability
    inferred_prior: Probability
    truth_present: tuple[Probability, Probability]
    truth_absent: tuple[Probability, Probability]
    inferred_present: tuple[Probability, Probability]
    inferred_absent: tuple[Probability, Probability]
    positive_threshold: Probability
    negative_threshold: Probability
    minimum_families: int = Field(ge=2)
    family_group_size: int = Field(ge=1)

    @model_validator(mode="after")
    def distributions(self):
        if not self.negative_threshold < self.positive_threshold:
            raise ValueError("Explicit classification abstention interval required")
        for p in (
            self.truth_present,
            self.truth_absent,
            self.inferred_present,
            self.inferred_absent,
        ):
            if abs(sum(p) - 1) > 1e-12:
                raise ValueError("Conditional options must sum to one")
        return self


def synthetic_config(**changes):
    # These numbers exist ONLY in a labelled synthetic study, never an operational config.
    values = dict(
        seed=247,
        learners=300,
        items=8,
        prevalence=0.2,
        inferred_prior=0.2,
        truth_present=(0.4, 0.6),
        truth_absent=(0.9, 0.1),
        inferred_present=(0.4, 0.6),
        inferred_absent=(0.9, 0.1),
        positive_threshold=0.8,
        negative_threshold=0.2,
        minimum_families=2,
        family_group_size=1,
    )
    return SimulationConfig.from_dict(values | changes)


def safe_ratio(a, b):
    return a / b if b else None


def metrics(rows):
    decided = [r for r in rows if r["classification"] != "ABSTAIN"]
    tp = sum(r["truth"] and r["classification"] == "POSITIVE" for r in decided)
    fp = sum(not r["truth"] and r["classification"] == "POSITIVE" for r in decided)
    fn = sum(r["truth"] and r["classification"] == "NEGATIVE" for r in decided)
    tn = sum(not r["truth"] and r["classification"] == "NEGATIVE" for r in decided)
    return {
        "learners": len(rows),
        "decided": len(decided),
        "abstained": len(rows) - len(decided),
        "coverage": len(decided) / len(rows),
        "insufficient_evidence_rate": 1 - len(decided) / len(rows),
        "tp_decided": tp,
        "fp_decided": fp,
        "fn_decided": fn,
        "tn_decided": tn,
        "precision_decided": safe_ratio(tp, tp + fp),
        "recall_decided": safe_ratio(tp, tp + fn),
        "f1_decided": safe_ratio(2 * tp, 2 * tp + fp + fn),
        "all_population_positive_detection_rate": safe_ratio(tp, sum(r["truth"] for r in rows)),
        "brier_all": sum((r["final_probability"] - int(r["truth"])) ** 2 for r in rows) / len(rows),
        "mean_entropy_reduction_all": sum(r["initial_entropy"] - r["final_entropy"] for r in rows)
        / len(rows),
        "mean_independent_families": sum(r["evidence_count"] for r in rows) / len(rows),
        "classification_scope": "SYNTHETIC research decisions; never official diagnosis",
        "conditional_metrics_note": (
            "Precision/recall/F1 exclude ABSTAIN; coverage and full-population "
            "detection rate are reported separately"
        ),
    }


def simulate(config: SimulationConfig):
    rng = np.random.default_rng(config.seed)
    families = [f"synthetic-family-{i // config.family_group_size}" for i in range(config.items)]
    raw = synthetic_model(
        items=config.items,
        family_ids=families,
        prior=config.inferred_prior,
        present=config.inferred_present,
        absent=config.inferred_absent,
    ).to_dict()
    raw["policy"].update(
        min_observations=config.minimum_families,
        min_independent_families=config.minimum_families,
        likely_threshold=config.positive_threshold,
        qualified_threshold=1.0,
    )
    from app.diagnosis.engine import DiagnosisModel

    model = DiagnosisModel.from_dict(raw)
    rows = []
    for index in range(config.learners):
        truth = bool(rng.random() < config.prevalence)
        state = initialize(model, f"synthetic-learner-{index}")
        cached_families = {}
        steps = []
        for item, q in enumerate(model.questions):
            before = summarize(model, state)["hypotheses"][0]["probability"]
            if q.family_id not in cached_families:
                vector = config.truth_present if truth else config.truth_absent
                cached_families[q.family_id] = q.option_ids[int(rng.choice(2, p=vector))]
            option = cached_families[q.family_id]
            result = update(
                model,
                state,
                Evidence(
                    item_id=f"synthetic-item-{index}-{item}",
                    question_version_id=q.question_version_id,
                    family_id=q.family_id,
                    option_id=option,
                ),
            )
            state = result.state
            summary = summarize(model, state)["hypotheses"][0]
            steps.append(
                {
                    "question_version_id": q.question_version_id,
                    "family_id": q.family_id,
                    "selected_option_id": option,
                    "posterior": summary["probability"],
                    "entropy_before": binary_entropy(before),
                    "entropy_after": binary_entropy(summary["probability"]),
                    "observation_count": state.observation_count,
                    "evidence_count": summary["evidence_count"],
                    "independent_family_count": summary["independent_family_count"],
                    "model_status": summary["status"],
                    "update_reason": result.reason,
                }
            )
        final = summarize(model, state)["hypotheses"][0]
        decision = (
            "POSITIVE"
            if final["status"] == "LIKELY"
            else "NEGATIVE"
            if final["independent_family_count"] >= config.minimum_families
            and final["probability"] <= config.negative_threshold
            else "ABSTAIN"
        )
        rows.append(
            {
                "synthetic_learner_id": index,
                "truth": truth,
                "prior": config.inferred_prior,
                "steps": steps,
                "final_probability": final["probability"],
                "initial_entropy": binary_entropy(config.inferred_prior),
                "final_entropy": binary_entropy(final["probability"]),
                "evidence_count": final["evidence_count"],
                "classification": decision,
            }
        )
    return {
        "label": "SYNTHETIC/SIMULATION",
        "engine_version": ENGINE_VERSION,
        "config": config.to_dict(),
        "model": model.to_dict(),
        "model_fingerprint": model.fingerprint,
        "metrics": metrics(rows),
        "learners": rows,
    }


def run(config, output: Path, *, sensitivity=False):
    output.mkdir(parents=True, exist_ok=False)
    started = time.perf_counter()
    scenarios = {"specified": simulate(config)}
    if sensitivity:
        scenarios["misspecified_prior"] = simulate(
            SimulationConfig.from_dict(config.to_dict() | {"inferred_prior": 0.6})
        )
        scenarios["misspecified_likelihood"] = simulate(
            SimulationConfig.from_dict(
                config.to_dict()
                | {"inferred_present": [0.15, 0.85], "inferred_absent": [0.75, 0.25]}
            )
        )
    deterministic = {
        "label": "SYNTHETIC/SIMULATION",
        "scenarios": scenarios,
        "note": (
            "One binary ground-truth construct; not empirical validation, "
            "IRT calibration or GACAT evidence"
        ),
    }
    target = output / "deterministic-results.json"
    target.write_bytes(
        (json.dumps(deterministic, sort_keys=True, indent=2, allow_nan=False) + "\n").encode(
            "utf-8"
        )
    )
    checksum = hashlib.sha256(target.read_bytes()).hexdigest()
    elapsed = time.perf_counter() - started
    runtime = {
        "label": "SYNTHETIC/SIMULATION",
        "elapsed_seconds": elapsed,
        "note": "Timing depends on environment and is excluded from deterministic results",
    }
    (output / "runtime.json").write_bytes((json.dumps(runtime, indent=2) + "\n").encode())
    try:
        commit = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, stderr=subprocess.DEVNULL
        ).strip()
    except (OSError, subprocess.CalledProcessError):
        commit = None
    manifest = {
        "label": "SYNTHETIC/SIMULATION",
        "config": config.to_dict(),
        "sensitivity": sensitivity,
        "deterministic_sha256": checksum,
        "deterministic_file": target.name,
        "engine_version": ENGINE_VERSION,
        "commit_sha": commit,
        "versions": {
            "python": platform.python_version(),
            "numpy": np.__version__,
            "pydantic": pydantic.__version__,
        },
        "source_sha256": {
            str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in [
                Path(__file__),
                ROOT / "research/simulation/diagnosis_synthetic.py",
                ROOT / "backend/app/diagnosis/engine.py",
            ]
        },
        "non_deterministic_fields": [
            "runtime.elapsed_seconds",
            "commit_sha",
            "versions",
        ],
        "elapsed_seconds": elapsed,
        "outcome": "No database, learner profile, Muse bank or production model was accessed",
    }
    (output / "manifest.json").write_bytes(
        (json.dumps(manifest, sort_keys=True, indent=2) + "\n").encode()
    )
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--seed", type=int, default=247)
    parser.add_argument("--learners", type=int, default=300)
    parser.add_argument("--items", type=int, default=8)
    parser.add_argument("--prevalence", type=float, default=0.2)
    parser.add_argument("--prior", type=float, default=0.2)
    parser.add_argument("--truth-present", type=float, nargs=2, default=[0.4, 0.6])
    parser.add_argument("--truth-absent", type=float, nargs=2, default=[0.9, 0.1])
    parser.add_argument("--inferred-present", type=float, nargs=2, default=[0.4, 0.6])
    parser.add_argument("--inferred-absent", type=float, nargs=2, default=[0.9, 0.1])
    parser.add_argument("--positive-threshold", type=float, default=0.8)
    parser.add_argument("--negative-threshold", type=float, default=0.2)
    parser.add_argument("--minimum-families", type=int, default=2)
    parser.add_argument("--family-group-size", type=int, default=1)
    parser.add_argument("--sensitivity", action="store_true")
    args = parser.parse_args()
    config = synthetic_config(
        seed=args.seed,
        learners=args.learners,
        items=args.items,
        prevalence=args.prevalence,
        inferred_prior=args.prior,
        truth_present=args.truth_present,
        truth_absent=args.truth_absent,
        inferred_present=args.inferred_present,
        inferred_absent=args.inferred_absent,
        positive_threshold=args.positive_threshold,
        negative_threshold=args.negative_threshold,
        minimum_families=args.minimum_families,
        family_group_size=args.family_group_size,
    )
    result = run(config, args.output, sensitivity=args.sensitivity)
    print(
        json.dumps(
            {
                "label": "SYNTHETIC/SIMULATION",
                "sha256": result["deterministic_sha256"],
                "elapsed_seconds": result["elapsed_seconds"],
            }
        )
    )


if __name__ == "__main__":
    main()

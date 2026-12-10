"""Reproducible SYNTHETIC/SIMULATION only; invokes the backend numerical engine directly."""

from __future__ import annotations

import argparse
import hashlib
import json
import platform
import subprocess
import sys
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path

import numpy as np
import scipy

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
from app.assessment.psychometrics import (  # noqa: E402
    ENGINE_VERSION,
    EAPConfig,
    MultiSkillState,
    estimate,
    rasch_probability,
)


@dataclass(frozen=True)
class Distribution:
    kind: str = "normal"
    location: float = 0.0
    scale: float = 1.0

    def __post_init__(self):
        if self.kind not in ("normal", "uniform"):
            raise ValueError("Supported distributions: normal and uniform")
        for value in (self.location, self.scale):
            if (
                isinstance(value, bool)
                or not isinstance(value, (int, float))
                or not np.isfinite(value)
            ):
                raise ValueError("Distribution parameters must be finite real numbers")
        if self.scale <= 0:
            raise ValueError("Distribution scale must be positive")

    def draw(self, rng, shape):
        if self.kind == "normal":
            return rng.normal(self.location, self.scale, shape)
        return rng.uniform(self.location - self.scale, self.location + self.scale, shape)


@dataclass(frozen=True)
class SimulationConfig:
    seed: int = 247
    learners: int = 500
    skills: int = 2
    items_per_skill: int = 24
    theta: Distribution = field(default_factory=Distribution)
    difficulty: Distribution = field(default_factory=lambda: Distribution(scale=1.2))
    eap: EAPConfig = field(default_factory=EAPConfig)

    def __post_init__(self):
        for name in ("seed", "learners", "skills", "items_per_skill"):
            value = getattr(self, name)
            if type(value) is not int or value < (0 if name == "seed" else 1):
                raise ValueError(f"Invalid {name}")
        if not isinstance(self.theta, Distribution) or not isinstance(
            self.difficulty, Distribution
        ):
            raise TypeError("Distribution configuration required")
        if not isinstance(self.eap, EAPConfig):
            raise TypeError("EAPConfig required")


def simulate(config: SimulationConfig) -> dict:
    streams = np.random.SeedSequence(config.seed).spawn(3)
    truth = config.theta.draw(np.random.default_rng(streams[0]), (config.learners, config.skills))
    difficulties = config.difficulty.draw(
        np.random.default_rng(streams[1]), (config.skills, config.items_per_skill)
    )
    probabilities = rasch_probability(truth[:, :, None], difficulties[None, :, :])
    responses = (
        np.random.default_rng(streams[2]).random(probabilities.shape) < probabilities
    ).astype(int)
    rows = []
    skill_ids = [f"synthetic-skill-{k + 1}" for k in range(config.skills)]
    for learner in range(config.learners):
        state = MultiSkillState.initialize(skill_ids, config.eap)
        for skill, key in enumerate(skill_ids):
            for item in range(config.items_per_skill):
                state = state.update_skill(
                    key, float(difficulties[skill, item]), int(responses[learner, skill, item])
                )
            result = estimate(state.for_skill(key))
            rows.append(
                {
                    "synthetic_learner": learner,
                    "synthetic_skill": key,
                    "theta_true_synthetic": float(truth[learner, skill]),
                    "theta_eap": result.eap,
                    "posterior_sd": result.sd,
                    "answered_count": result.answered_count,
                }
            )
    errors = np.array([row["theta_eap"] - row["theta_true_synthetic"] for row in rows])
    return {
        "data_class": "SYNTHETIC",
        "purpose": "SIMULATION",
        "parameter_kind": "SYNTHETIC",
        "engine_version": ENGINE_VERSION,
        "config": asdict(config),
        "estimates": rows,
        "synthetic_difficulties": difficulties.tolist(),
        "synthetic_responses": responses.tolist(),
        "metrics": {
            "rmse": float(np.sqrt(np.mean(errors**2))),
            "mae": float(np.mean(np.abs(errors))),
            "bias": float(np.mean(errors)),
        },
    }


def write_experiment(config: SimulationConfig, output: Path) -> dict:
    if output.exists() and any(output.iterdir()):
        raise ValueError("Use a new output directory; experiments are never overwritten")
    output.mkdir(parents=True, exist_ok=True)
    start = time.perf_counter()
    result = simulate(config)
    elapsed = time.perf_counter() - start
    data = json.dumps(result, sort_keys=True, separators=(",", ":"), allow_nan=False) + "\n"
    # Binary UTF-8/LF is identical on Windows and Unix: no text-mode newline translation.
    result_path = output / "deterministic-results.json"
    result_path.write_bytes(data.encode("utf-8"))
    result_sha256 = hashlib.sha256(result_path.read_bytes()).hexdigest()
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        dirty = bool(
            subprocess.check_output(
                ["git", "status", "--porcelain", "--untracked-files=no"], cwd=ROOT, text=True
            ).strip()
        )
    except (OSError, subprocess.CalledProcessError):
        commit = None
        dirty = None
    paths = [ROOT / "backend/app/assessment/psychometrics.py", Path(__file__)]
    manifest = {
        "data_class": "SYNTHETIC",
        "purpose": "SIMULATION",
        "parameter_kind": "SYNTHETIC",
        "bank": "Generated numeric items only; no Muse questions or participant records",
        "config": asdict(config),
        "rng": "NumPy PCG64; three spawned SeedSequence streams",
        "engine_version": ENGINE_VERSION,
        "commit_sha": commit,
        "tracked_tree_dirty": dirty,
        "versions": {
            "python": platform.python_version(),
            "numpy": np.__version__,
            "scipy": scipy.__version__,
        },
        "code_sha256": {
            p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in paths
        },
        "deterministic_results_sha256": result_sha256,
        "deterministic_results_encoding": "UTF-8",
        "deterministic_results_newline": "LF",
        "timing_file": "runtime.json",
        "limits": "No calibration, real learners or CAT/GACAT comparison",
    }
    (output / "manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    timing = {
        "data_class": "SYNTHETIC",
        "purpose": "SIMULATION",
        "elapsed_seconds": elapsed,
        "platform": platform.platform(),
        "processor": platform.processor(),
        "deterministic": False,
        "note": "Wall time and environment vary independently of seeded data",
    }
    (output / "runtime.json").write_text(json.dumps(timing, indent=2) + "\n", encoding="utf-8")
    return {
        **result["metrics"],
        "elapsed_seconds": elapsed,
        "rows": len(result["estimates"]),
        "deterministic_results_sha256": manifest["deterministic_results_sha256"],
    }


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--seed", type=int, default=247)
    p.add_argument("--learners", type=int, default=500)
    p.add_argument("--skills", type=int, default=2)
    p.add_argument("--items", type=int, default=24)
    for prefix, scale in (("theta", 1.0), ("difficulty", 1.2)):
        p.add_argument(f"--{prefix}-distribution", choices=["normal", "uniform"], default="normal")
        p.add_argument(f"--{prefix}-location", type=float, default=0)
        p.add_argument(f"--{prefix}-scale", type=float, default=scale)
    p.add_argument("--grid-min", type=float, default=-5)
    p.add_argument("--grid-max", type=float, default=5)
    p.add_argument("--grid-step", type=float, default=0.05)
    p.add_argument("--prior-mean", type=float, default=0)
    p.add_argument("--prior-sd", type=float, default=1)
    p.add_argument("--quadrature", choices=["trapezoid", "rectangle"], default="trapezoid")
    a = p.parse_args()
    config = SimulationConfig(
        a.seed,
        a.learners,
        a.skills,
        a.items,
        Distribution(a.theta_distribution, a.theta_location, a.theta_scale),
        Distribution(a.difficulty_distribution, a.difficulty_location, a.difficulty_scale),
        EAPConfig(a.grid_min, a.grid_max, a.grid_step, a.prior_mean, a.prior_sd, a.quadrature),
    )
    print(json.dumps(write_experiment(config, a.output), sort_keys=True))


if __name__ == "__main__":
    main()

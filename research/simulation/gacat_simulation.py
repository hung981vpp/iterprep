"""Reproducible SYNTHETIC comparison; no production writes or empirical claims."""

import argparse
import csv
import hashlib
import importlib.metadata
import io
import json
import math
import platform
import subprocess
import sys
import time
from collections import Counter
from dataclasses import asdict, dataclass
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
sys.path.insert(0, str(ROOT))

import numpy as np  # noqa: E402
from scipy.special import expit  # noqa: E402

from app.assessment import adaptive  # noqa: E402
from app.assessment.boundary import diagnostics  # noqa: E402
from app.assessment.configuration import BoundaryPolicy, StopPolicy  # noqa: E402
from app.assessment.psychometrics import (  # noqa: E402
    ENGINE_VERSION,
    EAPConfig,
    estimate,
    initialize,
    update,
)
from app.assessment.selection import eligible  # noqa: E402
from app.assessment.service import AssessmentService  # noqa: E402
from app.diagnosis import engine as diagnosis  # noqa: E402
from research.simulation.gacat_synthetic import bank, models, policy  # noqa: E402

LABEL = "SYNTHETIC/SIMULATION"


@dataclass(frozen=True)
class Config:
    seeds: tuple[int, ...] = (247, 248, 249)
    learners: int = 24
    skills: int = 2
    per_skill: int = 12
    budget: int = 12
    suite: str = "full"
    grid_min: float = -5.0
    grid_max: float = 5.0
    grid_step: float = 0.05
    prior_mean: float = 0.0
    prior_sd: float = 1.0

    def validate(self):
        if (
            not self.seeds
            or any(type(x) is not int or x < 0 for x in self.seeds)
            or len(set(self.seeds)) != len(self.seeds)
        ):
            raise ValueError("Unique nonnegative seeds required")
        if any(
            type(x) is not int for x in (self.learners, self.skills, self.per_skill, self.budget)
        ):
            raise ValueError("Integer sample sizes required")
        if (
            not 1 <= self.learners <= 10000
            or not 1 <= self.skills <= 8
            or not 2 <= self.per_skill <= 100
            or not 2 * self.skills <= self.budget <= self.skills * self.per_skill
        ):
            raise ValueError("Invalid synthetic sample/coverage/budget")
        if self.suite not in ("full", "smoke"):
            raise ValueError("Unknown scenario suite")
        self.engine()

    def engine(self):
        return EAPConfig(
            grid_min=self.grid_min,
            grid_max=self.grid_max,
            grid_step=self.grid_step,
            prior_mean=self.prior_mean,
            prior_sd=self.prior_sd,
            quadrature="trapezoid",
            scale_key="SYNTHETIC-gacat",
        )


def scenarios(suite):
    base = [("A_fixed", False, False, False, None), ("B_adaptive", True, False, False, None)]
    if suite == "smoke":
        return base
    return base + [
        (
            "C_weights_ability",
            True,
            False,
            False,
            {"alpha": 0.7, "beta": 0.1, "gamma": 0.1, "delta": 0.1},
        ),
        (
            "C_weights_diagnosis",
            True,
            False,
            False,
            {"alpha": 0.2, "beta": 0.6, "gamma": 0.1, "delta": 0.1},
        ),
        (
            "D_no_diagnosis",
            True,
            False,
            False,
            {"alpha": 0.6, "beta": 0.0, "gamma": 0.25, "delta": 0.15},
        ),
        (
            "D_no_role",
            True,
            False,
            False,
            {"alpha": 0.5, "beta": 0.35, "gamma": 0.0, "delta": 0.15},
        ),
        (
            "D_no_coverage_bonus",
            True,
            False,
            False,
            {"alpha": 0.5, "beta": 0.3, "gamma": 0.2, "delta": 0.0},
        ),
        (
            "D_information_only",
            True,
            False,
            False,
            {"alpha": 1.0, "beta": 0.0, "gamma": 0.0, "delta": 0.0},
        ),
        ("E_likelihood_misspecified", True, True, False, None),
        ("E_prior_misspecified", True, False, False, None),
        ("E_missing_coverage", True, False, True, None),
    ]


def uniform(*key):
    # Common potential outcome keyed ONLY by seed, learner and exact question, never strategy.
    return (int(adaptive.fingerprint(list(key))[:13], 16) + 0.5) / 2**52


def probability(state):
    log = state.hypotheses[0].log_probabilities[0]
    return math.exp(log) if log is not None else 0.0


def metric(rows):
    measured = [r for r in rows if not r["unmeasured"]]
    errors = np.array([r["theta_hat"] - r["true_theta"] for r in measured])
    decided = [r for r in rows if r["diagnosis_decision"] is not None]
    tp = sum(r["diagnosis_decision"] and r["true_hypothesis"] for r in decided)
    fp = sum(r["diagnosis_decision"] and not r["true_hypothesis"] for r in decided)
    fn = sum(not r["diagnosis_decision"] and r["true_hypothesis"] for r in decided)
    positives = sum(r["true_hypothesis"] for r in rows)
    precision = tp / (tp + fp) if tp + fp else None
    recall = tp / (tp + fn) if tp + fn else None
    f1 = 2 * tp / (2 * tp + fp + fn) if 2 * tp + fp + fn else None
    sessions = {(r["seed"], r["learner"]): r for r in rows}
    return {
        "n_skill_estimates": len(rows),
        "n_sessions": len(sessions),
        "rmse": float(np.sqrt(np.mean(errors**2))) if measured else None,
        "mae": float(np.mean(np.abs(errors))) if measured else None,
        "bias": float(np.mean(errors)) if measured else None,
        "posterior_sd": float(np.mean([r["posterior_sd"] for r in measured])) if measured else None,
        "unmeasured_count": len(rows) - len(measured),
        "mean_answers_per_skill": float(np.mean([r["answered_count"] for r in rows])),
        "mean_session_items": float(np.mean([r["total_answered"] for r in sessions.values()])),
        "coverage_rate": sum(r["coverage_met"] for r in sessions.values()) / len(sessions),
        "role_weighted_coverage": float(
            np.mean([r["role_weighted_coverage"] for r in sessions.values()])
        ),
        "diagnosis_precision_on_decided": precision,
        "diagnosis_recall_on_decided": recall,
        "diagnosis_f1_on_decided": f1,
        "decided_count": len(decided),
        "brier": float(
            np.mean([(r["diagnosis_probability"] - r["true_hypothesis"]) ** 2 for r in rows])
        ),
        "abstention_rate": 1 - len(decided) / len(rows),
        "full_population_detection_rate": tp / positives if positives else None,
        "boundary_warning_rate": sum(r["boundary_warning"] for r in rows) / len(rows),
        "insufficient_evidence_rate": sum(r["insufficient_evidence"] for r in sessions.values())
        / len(sessions),
        "stop_reasons": dict(sorted(Counter(r["stop_reason"] for r in sessions.values()).items())),
    }


def run(config: Config, output: Path):
    config.validate()
    if output.exists():
        raise FileExistsError("Preserve previous experiment evidence; use a new directory")
    output.mkdir(parents=True)
    started = time.perf_counter()
    skills = tuple(f"s{i}" for i in range(config.skills))
    rows = bank(skills=skills, per_skill=config.per_skill)
    role = {k: float(config.skills - i) for i, k in enumerate(skills)}
    role = {k: v / sum(role.values()) for k, v in role.items()}
    targets = {k: 2 for k in skills}
    engine = config.engine()
    boundary = BoundaryPolicy(
        version="SYNTHETIC-boundary-v1",
        accepted=True,
        evidence_ref=LABEL,
        edge_band=0.25,
        mass_threshold=0.1,
        distance_threshold=0.0,
        credible_level=0.9,
        sticky=True,
    )
    all_rows, paths, timings, manifests = [], [], [], []
    for scenario, adaptive_stop, misspecified, shortage, weights in scenarios(config.suite):
        used_bank = [
            q
            for q in rows
            if not shortage
            or q["skill_id"] != skills[-1]
            or q == next(x for x in rows if x["skill_id"] == skills[-1])
        ]
        ms = models(
            rows,
            prior=0.8 if scenario == "E_prior_misspecified" else 0.3,
            misspecified=misspecified,
        )
        stop = StopPolicy(
            min_total=2 * len(skills) if adaptive_stop else config.budget,
            max_total=config.budget,
            min_per_skill=2,
            max_sd=0.55,
        )
        for seed in config.seeds:
            for strategy in ("RANDOM_V1", "RULE_BASED_V1", "IRT_CAT_V1", "GACAT_V1"):
                p = policy(
                    strategy, skills=skills, targets=targets, weights=weights, seed=str(seed)
                )
                manifests.append(
                    {
                        "scenario": scenario,
                        "seed": seed,
                        "strategy": strategy,
                        "policy": p.model_dump(mode="json"),
                        "stop": stop.model_dump(),
                        "bank_hash": adaptive.fingerprint(
                            [
                                {k: str(v) if isinstance(v, datetime) else v for k, v in q.items()}
                                for q in used_bank
                            ]
                        ),
                        "models": [m.fingerprint for m in ms],
                    }
                )
                for learner in range(config.learners):
                    t0 = time.perf_counter()
                    rng = np.random.default_rng(np.random.SeedSequence([seed, learner, 247]))
                    truth = {k: float(rng.normal()) for k in skills}
                    latent = {k: bool(rng.random() < 0.3) for k in skills}
                    ctxid = f"SYNTHETIC:{seed}:{learner}"
                    states = {k: initialize(engine) for k in skills}
                    diagnostic = {m.skill_id: diagnosis.initialize(m, ctxid) for m in ms}
                    boundaries = {k: diagnostics(s, boundary) for k, s in states.items()}
                    exposed, history, path = set(), [], []
                    total = 0
                    while True:
                        sufficient = AssessmentService._sufficient(
                            SimpleNamespace(stop=stop),
                            states,
                            {k: {"boundary": v} for k, v in boundaries.items()},
                            targets,
                        )
                        if sufficient:
                            reason = "SUFFICIENT"
                            break
                        if total >= config.budget:
                            reason = "MAX_ITEMS"
                            break
                        pool = [
                            q
                            for q in used_bank
                            if eligible(
                                q,
                                {
                                    "activated_at": q["activated_at"],
                                    "retired_at": q["parameter_retired_at"],
                                    "scale_key": q["scale_key"],
                                    "kind": q["parameter_kind"],
                                },
                                skill_ids=set(skills),
                                level="FRESHER",
                                technology="synthetic",
                                scale_key=engine.scale_key,
                                parameter_kind="CALIBRATED",
                                now=datetime(2026, 1, 1, tzinfo=UTC),
                                exposed_families=exposed,
                            )
                        ]
                        context = adaptive.Context(
                            context_id=ctxid,
                            issuance_index=total + 1,
                            remaining=config.budget - total,
                            posteriors=states,
                            counts={k: s.answered_count for k, s in states.items()},
                            targets=targets,
                            role_weights=role,
                            config_fingerprint=engine.fingerprint,
                            scope_fingerprint="SYNTHETIC-fixed-scope",
                            models=ms,
                            diagnosis_states=tuple(diagnostic[m.skill_id] for m in ms),
                            model_scope_fingerprint=adaptive.fingerprint(
                                [m.fingerprint for m in ms]
                            ),
                            history=tuple(history),
                        )
                        ts = time.perf_counter()
                        selected = adaptive.select(pool, context, p)
                        timings.append(
                            {
                                "scenario": scenario,
                                "seed": seed,
                                "strategy": strategy,
                                "learner": learner,
                                "step": total + 1,
                                "selection_seconds": time.perf_counter() - ts,
                            }
                        )
                        if selected.stop_reason:
                            reason = selected.stop_reason
                            break
                        q = selected.candidate
                        k = q["skill_id"]
                        correctness = uniform(
                            seed, learner, q["question_version_id"], "correct"
                        ) < float(expit(truth[k] - q["b"]))
                        index = (
                            next(
                                i
                                for i, x in enumerate(rows)
                                if x["question_version_id"] == q["question_version_id"]
                            )
                            % config.per_skill
                        )
                        sensitivity = 0.55 + 0.35 * (index % 3) / 2
                        wrong_b = sensitivity if latent[k] else 1 - sensitivity
                        option = (
                            "A"
                            if correctness
                            else "B"
                            if uniform(seed, learner, q["question_version_id"], "distractor")
                            < wrong_b
                            else "C"
                        )
                        before = diagnosis.binary_entropy(probability(diagnostic[k]))
                        states[k] = update(states[k], q["b"], option == "A")
                        m = next(m for m in ms if m.skill_id == k)
                        diagnostic[k] = diagnosis.update(
                            m,
                            diagnostic[k],
                            diagnosis.Evidence(
                                item_id=f"SYNTHETIC-item-{total}",
                                question_version_id=q["question_version_id"],
                                family_id=q["family_key"],
                                option_id=option,
                            ),
                        ).state
                        boundaries[k] = diagnostics(states[k], boundary, boundaries[k])
                        exposed.add(q["family_key"])
                        history.append((k, option == "A"))
                        total += 1
                        path.append(
                            {
                                "step": total,
                                "question_version_id": q["question_version_id"],
                                "skill": k,
                                "option_id": option,
                                "is_correct": option == "A",
                                "theta_hat": estimate(states[k]).eap,
                                "diagnosis_probability": probability(diagnostic[k]),
                                "entropy_before": before,
                                "entropy_after": diagnosis.binary_entropy(
                                    probability(diagnostic[k])
                                ),
                                "evidence_count": diagnostic[k].hypotheses[0].evidence_count,
                                "components": selected.trace["components"],
                                "score": selected.trace["final_score"],
                            }
                        )
                    sufficient = AssessmentService._sufficient(
                        SimpleNamespace(stop=stop),
                        states,
                        {k: {"boundary": v} for k, v in boundaries.items()},
                        targets,
                    )
                    coverage = all(states[k].answered_count >= targets[k] for k in skills)
                    weighted_coverage = sum(
                        role[k] * min(1, states[k].answered_count / targets[k]) for k in skills
                    )
                    for k in skills:
                        e = estimate(states[k])
                        prob = probability(diagnostic[k])
                        n = diagnostic[k].hypotheses[0].evidence_count
                        # SYNTHETIC classification proposal; no publication thresholds.
                        decision = (
                            (prob >= 0.8) if n >= 2 and (prob >= 0.8 or prob <= 0.2) else None
                        )
                        all_rows.append(
                            {
                                "label": LABEL,
                                "scenario": scenario,
                                "seed": seed,
                                "strategy": strategy,
                                "learner": learner,
                                "skill": k,
                                "true_theta": truth[k],
                                "true_hypothesis": latent[k],
                                "theta_hat": e.eap,
                                "unmeasured": e.eap is None,
                                "posterior_sd": e.sd,
                                "answered_count": e.answered_count,
                                "diagnosis_probability": prob,
                                "diagnosis_decision": decision,
                                "diagnosis_evidence_count": n,
                                "total_answered": total,
                                "coverage_met": coverage,
                                "role_weighted_coverage": weighted_coverage,
                                "boundary_warning": boundaries[k]["warning"],
                                "insufficient_evidence": not sufficient,
                                "stop_reason": reason,
                            }
                        )
                    paths.append(
                        {
                            "scenario": scenario,
                            "seed": seed,
                            "strategy": strategy,
                            "learner": learner,
                            "observations": path,
                        }
                    )
                    timings.append(
                        {
                            "scenario": scenario,
                            "seed": seed,
                            "strategy": strategy,
                            "learner": learner,
                            "session_seconds": time.perf_counter() - t0,
                        }
                    )
    metrics = []
    for scenario, _, _, _, _ in scenarios(config.suite):
        for seed in config.seeds:
            for strategy in ("RANDOM_V1", "RULE_BASED_V1", "IRT_CAT_V1", "GACAT_V1"):
                group = [
                    r
                    for r in all_rows
                    if (r["scenario"], r["seed"], r["strategy"]) == (scenario, seed, strategy)
                ]
                for skill in ("ALL", *skills):
                    subset = group if skill == "ALL" else [r for r in group if r["skill"] == skill]
                    metrics.append(
                        {
                            "scenario": scenario,
                            "seed": seed,
                            "strategy": strategy,
                            "skill": skill,
                            **metric(subset),
                        }
                    )
    deterministic = {
        "label": LABEL,
        "config": asdict(config),
        "engine_version": ENGINE_VERSION,
        "diagnosis_engine_version": diagnosis.ENGINE_VERSION,
        "selector_version": adaptive.VERSION,
        "bank": [{k: str(v) if isinstance(v, datetime) else v for k, v in q.items()} for q in rows],
        "models": [m.to_dict() for m in models(rows)],
        "experiments": manifests,
        "estimates": all_rows,
        "paths": paths,
        "metrics": metrics,
    }
    files = {}

    def save(name, data):
        (output / name).write_bytes(data)
        actual = (output / name).read_bytes()
        files[name] = {"sha256": hashlib.sha256(actual).hexdigest(), "bytes": len(actual)}

    save(
        "deterministic-results.json",
        (json.dumps(deterministic, sort_keys=True, indent=2, allow_nan=False) + "\n").encode(
            "utf-8"
        ),
    )
    for name, values in (("estimates.csv", all_rows), ("metrics.csv", metrics)):
        buffer = io.StringIO(newline="")
        writer = csv.DictWriter(buffer, fieldnames=list(values[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(values)
        save(name, buffer.getvalue().encode("utf-8"))
    elapsed = time.perf_counter() - started
    save(
        "timing.json",
        (
            json.dumps(
                {
                    "label": LABEL,
                    "environment_dependent": True,
                    "runtime_seconds": elapsed,
                    "measurements": timings,
                },
                sort_keys=True,
                indent=2,
            )
            + "\n"
        ).encode("utf-8"),
    )
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    except (OSError, subprocess.CalledProcessError):
        commit = None
    sources = [
        ROOT / "research/simulation/gacat_simulation.py",
        ROOT / "research/simulation/gacat_synthetic.py",
        ROOT / "research/simulation/diagnosis_synthetic.py",
        *(
            ROOT / "backend/app/assessment" / n
            for n in (
                "adaptive.py",
                "psychometrics.py",
                "service.py",
                "selection.py",
                "boundary.py",
            )
        ),
        ROOT / "backend/app/diagnosis/engine.py",
        ROOT / "backend/app/diagnosis/runtime.py",
    ]
    manifest = {
        "label": LABEL,
        "experiment_id": output.name,
        "config": asdict(config),
        "commit_sha": commit,
        "working_tree_dirty": bool(
            subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True).strip()
        ),
        "source_hashes": {
            p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sources
        },
        "versions": {
            "python": platform.python_version(),
            **{x: importlib.metadata.version(x) for x in ("numpy", "scipy", "pydantic")},
        },
        "artifacts": files,
        "assumptions": {
            "ability": "iid Normal(0,1)",
            "hypothesis": "independent Bernoulli(.3) per skill",
            "correctness": "Rasch expit(theta-b)",
            "distractor": (
                "conditional on latent hypothesis; one chosen option supplies both "
                "engine observations"
            ),
            "likelihood_misspecification": (
                "All scenarios use a theta-independent P(A|H)=.5 diagnosis model; DGP "
                "P(A)=expit(theta-b) varies. NOT an exact matched-model simulation. E "
                "additionally reverses distractor likelihoods or shifts prior."
            ),
            "classification": (
                "SYNTHETIC only: >=2 families and p>=.8 positive / p<=.2 negative; "
                "otherwise abstain"
            ),
            "common_random_numbers": (
                "SHA-256(seed,learner,question,correct/distractor), strategy-independent"
            ),
            "weights": "Predeclared illustration, no tuning or test-set optimization",
            "shortage": (
                "E_missing_coverage fails before issuance, all abilities remain "
                "UNMEASURED; numeric prior baseline is explicitly flagged, not a "
                "measured ability"
            ),
            "eligibility": (
                "Virtual OPERATIONAL/CALIBRATED metadata is an isolated SYNTHETIC "
                "fixture only; no approval or calibration is written"
            ),
            "coverage": "All methods and ablations retain identical hard family feasibility",
        },
    }
    (output / "manifest.json").write_bytes(
        (json.dumps(manifest, sort_keys=True, indent=2) + "\n").encode("utf-8")
    )
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seeds", default="247,248,249")
    for key, default in (("learners", 24), ("skills", 2), ("per-skill", 12), ("budget", 12)):
        parser.add_argument("--" + key, type=int, default=default)
    parser.add_argument("--suite", choices=("full", "smoke"), default="full")
    for key, default in (
        ("grid-min", -5.0),
        ("grid-max", 5.0),
        ("grid-step", 0.05),
        ("prior-mean", 0.0),
        ("prior-sd", 1.0),
    ):
        parser.add_argument("--" + key, type=float, default=default)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    config = Config(
        seeds=tuple(int(s) for s in args.seeds.split(",")),
        learners=args.learners,
        skills=args.skills,
        per_skill=args.per_skill,
        budget=args.budget,
        suite=args.suite,
        grid_min=args.grid_min,
        grid_max=args.grid_max,
        grid_step=args.grid_step,
        prior_mean=args.prior_mean,
        prior_sd=args.prior_sd,
    )
    manifest = run(config, args.output)
    print(
        json.dumps(
            {
                "label": LABEL,
                "experiment_id": manifest["experiment_id"],
                "artifacts": manifest["artifacts"],
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()

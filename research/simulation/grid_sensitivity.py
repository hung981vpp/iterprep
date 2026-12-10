"""SYNTHETIC sensitivity: separate discretization, domain truncation and wall-time effects."""

import argparse
import json
import statistics
import sys
import time
from dataclasses import asdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT), str(ROOT / "backend")]
from app.assessment.psychometrics import (  # noqa: E402
    ENGINE_VERSION,
    EAPConfig,
    distribution_moments,
    expected_information,
    initialize,
    update,
)
from research.simulation.quadrature_reference import reference_moments  # noqa: E402


def analyze() -> tuple[dict, dict]:
    cases = json.loads((ROOT / "backend/tests/fixtures/rasch_eap_golden.json").read_text())["cases"]
    cases.append({"name": "boundary_stress", "responses": [(3.0, 1)] * 100, "config": {}})
    configs = [(-5, 5, 0.1), (-5, 5, 0.05), (-5, 5, 0.025), (-8, 8, 0.05), (-8, 8, 0.025)]
    rows = []
    timings = []
    for lower, upper, step in configs:
        for case in cases:
            config = EAPConfig(grid_min=lower, grid_max=upper, grid_step=step, **case["config"])
            domain_ref = reference_moments(
                case["responses"], lower=lower, upper=upper, **case["config"]
            )
            wide_ref = reference_moments(case["responses"], lower=-12, upper=12, **case["config"])
            durations = []
            for _ in range(5):
                start = time.perf_counter()
                state = initialize(config)
                for b, answer in case["responses"]:
                    state = update(state, b, answer)
                mean, var, sd = distribution_moments(state)
                durations.append(time.perf_counter() - start)
            actual = {
                "eap": mean,
                "variance": var,
                "sd": sd,
                "expected_information": expected_information(state, 0),
            }
            rows.append(
                {
                    "case": case["name"],
                    "config": asdict(config),
                    "points": config.point_count,
                    "actual": actual,
                    "domain_reference": domain_ref,
                    "wide_reference": wide_ref,
                    "discretization_abs_error": {k: abs(actual[k] - domain_ref[k]) for k in actual},
                    "versus_wide_domain_abs_error": {
                        k: abs(actual[k] - wide_ref[k]) for k in actual
                    },
                    "truncation_only_abs_error": {
                        k: abs(domain_ref[k] - wide_ref[k]) for k in actual
                    },
                }
            )
            timings.append(
                {
                    "case": case["name"],
                    "points": config.point_count,
                    "median_seconds": statistics.median(durations),
                    "samples_seconds": durations,
                }
            )
    return (
        {
            "data_class": "SYNTHETIC",
            "purpose": "SIMULATION",
            "engine_version": ENGINE_VERSION,
            "method": "Grid vs independent adaptive quadrature on matched domain and [-12,12]",
            "rows": rows,
            "limits": "Synthetic examples plus a boundary stress case, not an optimal-grid claim",
        },
        {
            "data_class": "SYNTHETIC",
            "purpose": "SIMULATION",
            "deterministic": False,
            "repeats": 5,
            "timings": timings,
        },
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists() and any(args.output.iterdir()):
        raise ValueError("Use new output directory")
    args.output.mkdir(parents=True, exist_ok=True)
    report, timings = analyze()
    (args.output / "sensitivity.json").write_text(
        json.dumps(report, indent=2, sort_keys=True) + "\n"
    )
    (args.output / "timings.json").write_text(json.dumps(timings, indent=2, sort_keys=True) + "\n")
    print(
        json.dumps(
            {
                "cases": len({row["case"] for row in report["rows"]}),
                "configurations": 5,
                "comparisons": len(report["rows"]),
            }
        )
    )


if __name__ == "__main__":
    main()

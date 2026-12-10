"""SYNTHETIC fixtures only. No production parameters, Muse content or participant data."""

from datetime import UTC, datetime
from uuid import NAMESPACE_URL, uuid5

import numpy as np

from app.assessment.adaptive import NORMALIZATION, VERSION, AdaptivePolicy, fingerprint
from app.diagnosis.engine import DiagnosisModel
from research.simulation.diagnosis_synthetic import synthetic_model


def policy(
    strategy="GACAT_V1",
    *,
    skills=("s0", "s1"),
    targets=None,
    weights=None,
    framework="SYNTHETIC",
    seed="247",
):
    return AdaptivePolicy.model_validate(
        {
            "version": VERSION,
            "strategy": strategy,
            "normalization": NORMALIZATION,
            "purpose": "TEST",
            "accepted": True,
            "evidence_ref": "SYNTHETIC test/research proposal only",
            "coverage": [
                {
                    "framework_id": framework,
                    "framework_version": 1,
                    "targets": targets or {k: 2 for k in skills},
                }
            ],
            "excluded_questions": [],
            "excluded_parameters": [],
            "excluded_families": [],
            "weights": (
                weights
                if weights is not None
                else {"alpha": 0.4, "beta": 0.3, "gamma": 0.2, "delta": 0.1}
            )
            if strategy == "GACAT_V1"
            else None,
            "random_seed": str(seed) if strategy == "RANDOM_V1" else None,
            "rule_initial_b": 0.0 if strategy == "RULE_BASED_V1" else None,
            "rule_step": 0.5 if strategy == "RULE_BASED_V1" else None,
        }
    )


def bank(*, skills=("s0", "s1"), per_skill=12):
    rows = []
    for skill in skills:
        for i, difficulty in enumerate(np.linspace(-2.5, 2.5, per_skill)):
            identity = f"SYNTHETIC-gacat-{skill}-{i}"
            rows.append(
                {
                    "question_version_id": str(uuid5(NAMESPACE_URL, identity)),
                    "parameter_id": str(uuid5(NAMESPACE_URL, identity + ":parameter")),
                    "family_key": str(uuid5(NAMESPACE_URL, identity + ":family")),
                    "skill_id": skill,
                    "b": float(difficulty),
                    "content_hash": fingerprint(identity),
                    "level": "FRESHER",
                    "technologies": ["synthetic"],
                    "retired_at": None,
                    "review_status": "APPROVED",
                    "validation_status": "VALID",
                    # Virtual hard-eligibility fixture, not an installed operational bank.
                    "data_scope": "OPERATIONAL",
                    "origin": "EXPERT",
                    "parameter_kind": "CALIBRATED",
                    "scale_key": "SYNTHETIC-gacat",
                    "activated_at": datetime(2020, 1, 1, tzinfo=UTC),
                    "parameter_retired_at": None,
                    "research_label": "SYNTHETIC/SIMULATION",
                }
            )
    return rows


def models(rows, *, prior=0.3, misspecified=False):
    result = []
    for skill in sorted({q["skill_id"] for q in rows}):
        qs = [q for q in rows if q["skill_id"] == skill]
        model = synthetic_model(
            skill_id=skill,
            model_id="SYNTHETIC-gacat-" + skill,
            scope_id="SYNTHETIC-local",
            prior=prior,
            question_ids=[q["question_version_id"] for q in qs],
            family_ids=[q["family_key"] for q in qs],
            content_hashes=[q["content_hash"] for q in qs],
            option_ids=("A", "B", "C"),
            present=(0.5, 0.1, 0.4) if misspecified else (0.5, 0.4, 0.1),
            absent=(0.5, 0.4, 0.1) if misspecified else (0.5, 0.1, 0.4),
        )
        raw = model.to_dict()
        for i, q in enumerate(raw["questions"]):
            sensitivity = 0.55 + 0.35 * (i % 3) / 2
            if misspecified:
                sensitivity = 1 - sensitivity
            q["likelihoods"][0]["present"] = [0.5, 0.5 * sensitivity, 0.5 * (1 - sensitivity)]
            q["likelihoods"][0]["absent"] = [0.5, 0.5 * (1 - sensitivity), 0.5 * sensitivity]
        result.append(DiagnosisModel.from_dict(raw))
    return tuple(result)

"""Explicit SYNTHETIC model factory for tests/simulation ONLY. Never a production default."""

import hashlib

from app.diagnosis.engine import ENGINE_VERSION, DiagnosisModel


def synthetic_model(
    *,
    items=8,
    skill_id="synthetic-skill",
    scope_id="synthetic-scope",
    model_id="synthetic-model",
    prior=0.2,
    present=(0.4, 0.6),
    absent=(0.9, 0.1),
    question_ids=None,
    family_ids=None,
    option_ids=("A", "B"),
    content_hashes=None,
):
    ids = (
        question_ids
        if question_ids is not None
        else [f"synthetic-question-{i}" for i in range(items)]
    )
    families = (
        family_ids if family_ids is not None else [f"synthetic-family-{i}" for i in range(len(ids))]
    )
    return DiagnosisModel.from_dict(
        {
            "schema_version": 2,
            "engine_version": ENGINE_VERSION,
            "model_id": model_id,
            "version": "SYNTHETIC-v1",
            "skill_id": skill_id,
            "scope_id": scope_id,
            "data_scope": "SYNTHETIC",
            "validation_status": "VALIDATED",
            "evidence_ref": "SYNTHETIC TEST/SIMULATION ONLY; not an empirically validated model",
            "provenance": {
                "author_type": "SYNTHETIC",
                "producer": "IterPrep numerical fixture",
                "source_version": "SYNTHETIC-v1",
                "reference": "SYNTHETIC TEST/SIMULATION ONLY; no participant or Muse data",
            },
            "hypotheses": [
                {
                    "hypothesis_id": "synthetic-h1",
                    "name": "SYNTHETIC hypothesis",
                    "description": "Binary simulation construct; no real misconception taxonomy",
                    "prior": prior,
                    "evidence_ref": "SYNTHETIC prior",
                }
            ],
            "questions": [
                {
                    "question_version_id": q,
                    "content_hash": (
                        content_hashes[i]
                        if content_hashes is not None
                        else hashlib.sha256(("SYNTHETIC virtual content:" + q).encode()).hexdigest()
                    ),
                    "family_id": f,
                    "option_ids": list(option_ids),
                    "hypothesis_ids": ["synthetic-h1"],
                    "validation_status": "VALIDATED",
                    "evidence_ref": "SYNTHETIC mapping",
                    "likelihoods": [
                        {
                            "hypothesis_id": "synthetic-h1",
                            "present": list(present),
                            "absent": list(absent),
                            "validation_status": "VALIDATED",
                            "evidence_ref": "SYNTHETIC likelihood",
                        }
                    ],
                }
                for i, (q, f) in enumerate(zip(ids, families, strict=True))
            ],
            "policy": {
                "version": "SYNTHETIC-policy-v1",
                "validation_status": "CANDIDATE",
                "data_scope": "SYNTHETIC",
                "accepted": False,
                "evidence_ref": "SYNTHETIC thresholds ONLY",
                "min_observations": 2,
                "min_independent_families": 2,
                "min_supporting_families": 1,
                "likely_threshold": 0.8,
                "qualified_threshold": 0.95,
            },
        }
    )

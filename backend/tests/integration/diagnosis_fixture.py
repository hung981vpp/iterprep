"""Disposable SYNTHETIC diagnosis configurations only; never load into hosted systems."""

import sys
from copy import deepcopy
from pathlib import Path

from psycopg.types.json import Jsonb

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from app.diagnosis.engine import (  # noqa: E402
    ENGINE_VERSION,
    DiagnosisModel,
)
from app.diagnosis.runtime import ModelApplication, ModelBundle  # noqa: E402
from research.simulation.diagnosis_synthetic import synthetic_model  # noqa: E402


def install_diagnosis(
    e,
    *,
    missing_mapping=False,
    missing_likelihood=False,
    zero_prediction=False,
    omit_skill=None,
    prior=0.2,
    reverse_options=False,
    policy_absent=False,
    transform=None,
    total=4,
):
    version = e.db.execute(
        "select coalesce(max(version),0)+1 as version from app_private.assessment_configs"
    ).fetchone()["version"]
    rows = e.db.execute(
        "select id,skill_id,family_key,options,content_hash "
        "from app_private.question_versions order by id"
    ).fetchall()
    models = []
    for skill in e.skills:
        if str(skill) == str(omit_skill):
            continue
        qs = [q for q in rows if str(q["skill_id"]) == str(skill)]
        present, absent = ((1.0, 0.0), (1.0, 0.0)) if zero_prediction else ((0.4, 0.6), (0.9, 0.1))
        ids = ("A", "B")
        if reverse_options:
            ids = ("B", "A")
            present = present[::-1]
            absent = absent[::-1]
        model = synthetic_model(
            skill_id=str(skill),
            scope_id="SYNTHETIC-local-scope",
            model_id="SYNTHETIC-model-" + str(skill),
            prior=prior,
            present=present,
            absent=absent,
            question_ids=[str(q["id"]) for q in qs],
            family_ids=[str(q["family_key"]) for q in qs],
            option_ids=ids,
            content_hashes=[q["content_hash"] for q in qs],
        )
        raw = model.to_dict()
        raw["version"] = f"SYNTHETIC-v{version}"
        if missing_mapping:
            raw["questions"] = []
        if missing_likelihood:
            for q in raw["questions"]:
                q["likelihoods"] = []
        if policy_absent:
            raw["policy"] = None
        if transform:
            transform(raw)
        models.append(DiagnosisModel.from_dict(raw))
    bundle = ModelBundle(
        schema_version=2,
        engine_version=ENGINE_VERSION,
        models=tuple(models),
        applications=tuple(
            ModelApplication(
                model_id=m.model_id,
                framework_id=str(e.framework),
                framework_version=1,
                scale_link_version=1,
                evidence_ref="SYNTHETIC framework fit only",
            )
            for m in models
        ),
    )
    settings = deepcopy(e.settings)
    settings["assessment_service"]["stop"] = {
        "min_total": total,
        "max_total": total,
        "min_per_skill": total // 2,
        "max_sd": 5.0,
    }
    settings["min_items"] = settings["max_items"] = total
    settings["knowledge_diagnosis"] = bundle.to_dict()
    cfg = e.db.execute(
        """insert into app_private.assessment_configs
        (version,algorithm_version,scale_key,measurement_mode,settings,created_by)
        values(%s,%s,'synthetic-test-scale','CALIBRATED',%s,%s) returning id""",
        (version, settings["assessment_service"]["engine_version"], Jsonb(settings), e.expert),
    ).fetchone()["id"]
    e.db.execute("update app_private.assessment_configs set status='PUBLISHED' where id=%s", (cfg,))
    e.config, e.settings = cfg, settings
    return bundle


def knowledge_rows(e, identifier):
    return {str(r["skill_id"]): r["diagnosis_state"] for r in e.repository.states(e.db, identifier)}

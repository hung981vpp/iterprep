"""Versioned adaptive settings only for disposable SYNTHETIC database fixtures."""

import sys
from copy import deepcopy
from pathlib import Path

from psycopg.types.json import Jsonb

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from research.simulation.gacat_synthetic import policy  # noqa: E402


def install_adaptive(
    e, strategy="GACAT_V1", *, targets=None, transform=None, measurement_mode="CALIBRATED"
):
    settings = deepcopy(e.settings)
    minimum = settings["assessment_service"]["stop"]["min_per_skill"]
    p = policy(
        strategy,
        skills=tuple(map(str, e.skills)),
        framework=str(e.framework),
        targets=targets or {str(k): minimum for k in e.skills},
    )
    settings["assessment_service"]["selection"] = strategy
    settings["assessment_service"]["adaptive_selection"] = p.model_dump(mode="json")
    settings["assessment_service"]["adaptive_selection"]["purpose"] = settings[
        "assessment_service"
    ]["purpose"]
    if transform:
        transform(settings)
    version = e.db.execute(
        "select coalesce(max(version),0)+1 as version from app_private.assessment_configs"
    ).fetchone()["version"]
    cfg = e.db.execute(
        """insert into app_private.assessment_configs
        (version,algorithm_version,scale_key,measurement_mode,settings,created_by)
        values(%s,%s,'synthetic-test-scale',%s,%s,%s) returning id""",
        (
            version,
            settings["assessment_service"]["engine_version"],
            measurement_mode,
            Jsonb(settings),
            e.expert,
        ),
    ).fetchone()["id"]
    e.db.execute("update app_private.assessment_configs set status='PUBLISHED' where id=%s", (cfg,))
    e.config, e.settings = cfg, settings
    return p

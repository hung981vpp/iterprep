"""The Mobile synthetic wire fixture is validated against real safe backend DTOs."""

import json
from pathlib import Path

from app.assessment.schemas import Readiness, Session


def test_mobile_assessment_fixture_matches_backend_contract():
    path = Path(__file__).resolve().parents[3] / "mobile/test/fixtures/assessment_contract.json"
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["label"] == "SYNTHETIC_CLIENT_CONTRACT_ONLY"
    Readiness.model_validate(raw["readiness"])
    for key in ("active", "completed_unpublished"):
        result = Session.model_validate(raw[key])
        assert not result.result_available
        assert result.results == []
        assert not any(
            secret in json.dumps(raw[key])
            for secret in (
                "correct_option",
                "explanation",
                "distractor_tags",
                "posterior",
                "selection_trace",
            )
        )

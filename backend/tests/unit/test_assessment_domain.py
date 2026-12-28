from copy import deepcopy
from datetime import UTC, datetime
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.assessment.boundary import diagnostics
from app.assessment.configuration import BoundaryPolicy
from app.assessment.psychometrics import EAPConfig, initialize, update
from app.assessment.repository import digest
from app.assessment.schemas import AnswerRequest, StartRequest
from app.assessment.selection import RoundRobinUUID, eligible
from app.core.settings import Settings


def boundary_policy(**changes):
    return BoundaryPolicy(
        version="SYNTHETIC",
        accepted=True,
        evidence_ref="TEST ONLY",
        edge_band=0.25,
        mass_threshold=0.1,
        distance_threshold=0.0,
        credible_level=0.9,
        sticky=True,
        **changes,
    )


def test_boundary_stress_quantiles_mode_and_conditional_mass():
    state = initialize(EAPConfig())
    for _ in range(100):
        state = update(state, 3, 1)
    info = diagnostics(state, boundary_policy())
    assert info["warning"] and info["mode_at_endpoint"] and info["right_mass"] > 0.8
    assert 0 <= info["left_mass"] <= 1 and 0 <= info["right_mass"] <= 1
    assert info["mode_distance_right"] == 0
    assert -5 <= info["credible_interval"][0] <= info["credible_interval"][1] <= 5
    assert "not probability outside" in info["interpretation"]
    interior = diagnostics(initialize(), boundary_policy())
    assert not interior["warning"]
    assert diagnostics(initialize(), boundary_policy(), info)["warning"]


def base_item():
    family = uuid4()
    skill = uuid4()
    q = {
        "skill_id": skill,
        "level": "FRESHER",
        "technologies": ["python"],
        "family_key": family,
        "retired_at": None,
        "review_status": "APPROVED",
        "validation_status": "VALID",
        "data_scope": "OPERATIONAL",
        "origin": "EXPERT",
    }
    p = {
        "activated_at": datetime(2020, 1, 1, tzinfo=UTC),
        "retired_at": None,
        "scale_key": "test",
        "kind": "CALIBRATED",
    }
    options = {
        "skill_ids": {str(skill)},
        "level": "FRESHER",
        "technology": "python",
        "scale_key": "test",
        "parameter_kind": "CALIBRATED",
        "now": datetime.now(UTC),
        "exposed_families": set(),
    }
    return q, p, options


@pytest.mark.parametrize(
    "field,value",
    [
        ("review_status", "DRAFT"),
        ("review_status", "IN_REVIEW"),
        ("validation_status", "PRACTICE_READY"),
        ("data_scope", "RESEARCH"),
        ("retired_at", "retired"),
        ("level", "INTERN"),
        ("technologies", ["typescript"]),
        ("skill_id", uuid4()),
    ],
)
def test_hard_question_eligibility_filters(field, value):
    q, p, options = base_item()
    assert eligible(q, p, **options)
    q[field] = value
    assert not eligible(q, p, **options)


@pytest.mark.parametrize(
    "field,value",
    [
        ("scale_key", "wrong"),
        ("kind", "PROVISIONAL"),
        ("activated_at", None),
        ("activated_at", datetime(2100, 1, 1, tzinfo=UTC)),
        ("retired_at", "retired"),
    ],
)
def test_parameter_filters(field, value):
    q, p, options = base_item()
    p[field] = value
    assert not eligible(q, p, **options)


def test_ai_provisional_and_exposed_families_are_excluded():
    q, p, options = base_item()
    q["origin"] = "AI"
    p["kind"] = "PROVISIONAL"
    options["parameter_kind"] = "PROVISIONAL"
    assert not eligible(q, p, **options)
    p["kind"] = "CALIBRATED"
    options["parameter_kind"] = "CALIBRATED"
    assert eligible(q, p, **options)
    options["exposed_families"] = {str(q["family_key"])}
    assert not eligible(q, p, **options)


def test_selector_determinism_and_canonical_jsonb_numbers():
    rows = [
        {"skill_id": "a", "question_version_id": "2"},
        {"skill_id": "b", "question_version_id": "1"},
    ]
    selector = RoundRobinUUID()
    before = deepcopy(rows)
    assert selector.select(rows, {"a": 1, "b": 0}) == rows[1]
    assert selector.select(rows[::-1], {"a": 0, "b": 0}) == rows[0]
    assert rows == before
    assert digest({"grid": [0.0, 1.0], "nested": {"sd": 1.0}}) == digest(
        {"grid": [0, 1], "nested": {"sd": 1}}
    )


@pytest.mark.parametrize(
    "extra",
    [
        {"is_correct": True},
        {"b": 0},
        {"theta": 0},
        {"skill_id": str(uuid4())},
        {"posterior": [1]},
        {"synthetic": True},
    ],
)
def test_client_cannot_supply_scoring_or_synthetic_bypass(extra):
    with pytest.raises(ValidationError):
        AnswerRequest(item_id=uuid4(), option_id="A", **extra)


def test_reassess_and_test_flags_not_accepted_as_start_inputs():
    with pytest.raises(ValidationError):
        StartRequest(goal_id=uuid4(), mode="REASSESS")
    with pytest.raises(ValidationError):
        StartRequest(goal_id=uuid4(), synthetic=True)


def test_assessment_runtime_settings_require_own_login_and_verified_tls():
    url = "postgresql://tn_assessment_api@db.example.invalid/postgres?sslmode=verify-full"
    assert Settings(_env_file=None, assessment_database_url=url)
    for invalid in [
        url.replace("tn_assessment_api", "postgres"),
        url.replace("verify-full", "require"),
    ]:
        with pytest.raises(ValidationError):
            Settings(_env_file=None, assessment_database_url=invalid)


@pytest.mark.parametrize("origin", ["AI", "EXPERT"])
def test_reviewed_research_provisional_is_only_eligible_in_explicit_exploratory(origin):
    q, p, options = base_item()
    q.update(origin=origin, data_scope="RESEARCH")
    p["kind"] = options["parameter_kind"] = "PROVISIONAL"
    assert not eligible(q, p, **options)
    options["measurement_mode"] = "EXPLORATORY"
    assert eligible(q, p, **options)
    options["measurement_mode"] = "invalid"
    assert not eligible(q, p, **options)
    options["measurement_mode"] = "EXPLORATORY"
    p["kind"] = options["parameter_kind"] = "CALIBRATED"
    assert not eligible(q, p, **options)


@pytest.mark.parametrize(
    "field,value",
    [
        ("review_status", "DRAFT"),
        ("review_status", "IN_REVIEW"),
        ("validation_status", "PRACTICE_READY"),
        ("retired_at", "retired"),
        ("data_scope", "unknown"),
        ("technologies", ["wrong"]),
    ],
)
def test_exploratory_does_not_bypass_content_guards(field, value):
    q, p, options = base_item()
    q.update(origin="AI", data_scope="RESEARCH")
    p["kind"] = options["parameter_kind"] = "PROVISIONAL"
    options["measurement_mode"] = "EXPLORATORY"
    assert eligible(q, p, **options)
    q[field] = value
    assert not eligible(q, p, **options)

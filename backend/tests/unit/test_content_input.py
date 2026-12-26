from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.content.authoring_schemas import (
    FrameworkCreate,
    FrameworkUpdate,
    PublicationRequest,
    SkillCreate,
    SkillUpdate,
    TechnologyCreate,
    TechnologyUpdate,
)


@pytest.mark.parametrize(
    "model,payload",
    [
        (TechnologyCreate, {"code": "Bad-Code", "name": "Name"}),
        (TechnologyCreate, {"code": "valid", "name": "bad\nname"}),
        (TechnologyUpdate, {}),
        (TechnologyUpdate, {"name": None}),
        (TechnologyUpdate, {"code": "changed"}),
        (TechnologyUpdate, {"is_active": "true"}),
        (TechnologyCreate, {"code": "valid", "name": "Name", "description": "x" * 4001}),
        (TechnologyUpdate, {"description": "x" * 4001}),
        (TechnologyUpdate, {"description": "null\x00text"}),
        (TechnologyUpdate, {"description": None, "name": None}),
        (SkillCreate, {"code": "valid", "name": "x" * 161}),
        (SkillCreate, {"code": "valid", "name": "Name", "misconceptions": [{"untyped": "value"}]}),
        (SkillUpdate, {}),
        (SkillUpdate, {"description": "null\x00text"}),
        (SkillUpdate, {"misconceptions": None}),
        (FrameworkUpdate, {"expected_revision": 0, "skills": []}),
        (
            FrameworkUpdate,
            {
                "expected_revision": 1,
                "skills": [{"skill_id": str(uuid4()), "weight": 0, "target_theta": 0}],
            },
        ),
        (
            FrameworkUpdate,
            {
                "expected_revision": 1,
                "skills": [{"skill_id": str(uuid4()), "weight": 1, "target_theta": "unknown"}],
            },
        ),
        (
            FrameworkUpdate,
            {
                "expected_revision": 1,
                "skills": [{"skill_id": str(uuid4()), "weight": 1, "target_theta": float("inf")}],
            },
        ),
        (PublicationRequest, {"expected_revision": 1, "approval_note": " "}),
        (
            PublicationRequest,
            {"expected_revision": 1, "approval_note": "ok", "approved_by": str(uuid4())},
        ),
    ],
)
def test_invalid_authoring_inputs_cannot_override_backend_fields(model, payload):
    with pytest.raises(ValidationError):
        model.model_validate(payload)


def test_technology_description_distinguishes_omission_from_explicit_clear():
    assert TechnologyCreate(code="valid", name="Name").description is None
    assert TechnologyUpdate(name="Name").model_dump(exclude_unset=True) == {"name": "Name"}
    assert TechnologyUpdate(description=None).model_dump(exclude_unset=True) == {
        "description": None
    }
    assert TechnologyUpdate(description="  First line\nSecond line  ").description == (
        "First line\nSecond line"
    )
    assert TechnologyUpdate(description="x" * 4000).description == "x" * 4000


def test_duplicate_skills_and_client_supplied_version_or_author_are_rejected():
    skill = {"skill_id": str(uuid4()), "weight": 1, "target_theta": 0}
    data = {
        "career_role_id": str(uuid4()),
        "technology": "python",
        "level": "FRESHER",
        "skills": [skill],
    }
    for values in (
        {"skills": [skill, skill]},
        {"version": 7},
        {"created_by": str(uuid4())},
        {"status": "PUBLISHED"},
    ):
        with pytest.raises(ValidationError):
            FrameworkCreate.model_validate(data | values)
    assert FrameworkCreate.model_validate(data).skills[0].target_theta == 0


def test_draft_accepts_unknown_target_but_bounds_editorial_content():
    value = FrameworkUpdate.model_validate(
        {
            "expected_revision": 1,
            "skills": [{"skill_id": str(uuid4()), "weight": 4, "target_theta": None}],
        }
    )
    assert value.skills[0].target_theta is None
    with pytest.raises(ValidationError):
        FrameworkUpdate.model_validate(
            {"expected_revision": 1, "skills": [], "review_content": {"summary": "x" * 200000}}
        )

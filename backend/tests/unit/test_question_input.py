from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.questions.schemas import QuestionCreate, Reference, ReviewRequest


def payload():
    return dict(
        skill_id=uuid4(),
        family_key=uuid4(),
        level="FRESHER",
        technologies=["python"],
        stem="Fixture only",
        options=[{"id": "A", "text": "alpha"}, {"id": "B", "text": "beta"}],
        correct_option="A",
        explanation="Fixture only",
    )


@pytest.mark.parametrize(
    "change",
    [
        {"correct_option": "missing"},
        {"options": [{"id": "A", "text": "alpha"}, {"id": "A", "text": "beta"}]},
        {"options": [{"id": "A", "text": "same"}, {"id": "B", "text": " SAME "}]},
        {"distractor_tags": {"A": "not allowed"}},
        {"technologies": ["python", "python"]},
        {"technologies": ["PYTHON"]},
        {"kind": "CODE_SINGLE_CHOICE"},
        {"origin": "EXPERT"},
        {"review_status": "APPROVED"},
        {"external_batch_id": str(uuid4())},
    ],
)
def test_invalid_or_client_controlled_question_fields_are_rejected(change):
    with pytest.raises(ValidationError):
        QuestionCreate(**{**payload(), **change})


@pytest.mark.parametrize(
    "url", ["http://example.test", "https://user:pass@example.test", "javascript:alert(1)"]
)
def test_bibliography_urls_cannot_have_credentials_or_non_https_schemes(url):
    with pytest.raises(ValidationError):
        Reference(reference_url=url, title="Fixture", license_note="Fixture")


def test_approval_requires_explicit_source_key_and_family_confirmation():
    with pytest.raises(ValidationError):
        ReviewRequest(expected_revision=1, decision="APPROVE", reason="Fixture", rubric={})
    assert (
        ReviewRequest(expected_revision=1, decision="REVISE", reason="Fixture", rubric={}).decision
        == "REVISE"
    )

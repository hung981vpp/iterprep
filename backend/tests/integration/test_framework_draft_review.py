"""Draft content can be complete before a measurement target exists."""

from uuid import uuid4

import psycopg
import pytest
from test_content_postgres import (  # noqa: F401
    ADMIN,
    EXPERT,
    database,
    expect_error,
    publish,
    setup,
)

from app.content.authoring_schemas import ExpectedRevision, FrameworkUpdate
from app.core.database import DatabaseUnavailable


def test_draft_null_target_cannot_publish_and_clone_keeps_notes(setup):  # noqa: F811
    db, repo, body, _, _ = setup
    initial = repo.create_framework(ADMIN, body, uuid4())
    draft = repo.create_framework(
        ADMIN, ExpectedRevision(expected_revision=initial.revision), uuid4(), source=initial.id
    )
    values = [s.model_dump() for s in body.skills]
    values[0]["target_theta"] = None
    notes = {"summary": "Fixture only", "criteria": [{"id": "C1", "title": "Fixture criterion"}]}
    draft = repo.update_framework(
        ADMIN,
        draft.id,
        FrameworkUpdate(expected_revision=draft.revision, skills=values, review_content=notes),
    )
    assert draft.skills[0].target_theta is None and draft.review_content == notes
    assert repo.framework(ADMIN, initial.id).review_content == {}
    check = repo.publication_check(ADMIN, draft.id)
    assert not check.ready and {i.code for i in check.issues} == {"missing_target"}
    expect_error("publication_not_ready", lambda: publish(repo, draft))
    with pytest.raises(DatabaseUnavailable):
        from pg_support import Database

        with Database(db, "tn_content").transaction(EXPERT) as c:
            c.execute(
                "update app_private.frameworks set status='PUBLISHED',approved_by=%s,"
                "approval_note='fixture' where id=%s",
                (EXPERT, draft.id),
            )
    clone = repo.create_framework(
        ADMIN, ExpectedRevision(expected_revision=draft.revision), uuid4(), source=draft.id
    )
    assert clone.review_content == notes and clone.skills[0].target_theta is None
    # Existing form updates that omit notes preserve them; they do not silently clear evidence.
    ready = repo.update_framework(
        ADMIN, clone.id, FrameworkUpdate(expected_revision=clone.revision, skills=body.skills)
    )
    assert ready.review_content == notes
    assert repo.publication_check(ADMIN, ready.id).ready
    live = publish(repo, ready)
    with pytest.raises(psycopg.errors.CheckViolation):
        db.execute("update app_private.frameworks set review_content='{}' where id=%s", (live.id,))
    with pytest.raises(psycopg.errors.CheckViolation):
        db.execute(
            "update app_private.framework_skills set target_theta=null where framework_id=%s",
            (live.id,),
        )

from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from pg_support import Database
from test_content_postgres import ADMIN, EXPERT, LEARNER, LOCKED, database  # noqa: F401

from app.content.authoring_repository import ContentError, ContentRepository
from app.content.authoring_schemas import SkillCreate, TechnologyCreate
from app.core.database import DatabaseUnavailable
from app.core.settings import Settings
from app.identity.dependencies import get_current_user
from app.identity.principal import Principal
from app.main import create_app
from app.questions.repository import QuestionRepository
from app.questions.schemas import QuestionCreate, QuestionUpdate, ReviewRequest


@pytest.fixture
def q_setup(database):  # noqa: F811 - imported pytest fixture
    repo = QuestionRepository(Database(database, "tn_content"))
    catalog = ContentRepository(Database(database, "tn_content"))
    code = "fixture_" + uuid4().hex
    tech = catalog.create_technology(EXPERT, TechnologyCreate(code=code, name="Fixture only"))
    skill = catalog.create_skill(EXPERT, SkillCreate(code=code, name="Fixture only"))
    body = QuestionCreate(
        family_key=uuid4(),
        skill_id=skill.id,
        level="FRESHER",
        technologies=[tech.code],
        stem="Fixture only: select the named symbol.",
        options=[{"id": "A", "text": "alpha"}, {"id": "B", "text": "beta"}],
        correct_option="A",
        explanation="Fixture only, not a research-bank answer.",
        distractor_tags={"B": "fixture misconception"},
        references=[
            {
                "reference_url": "https://example.invalid/fixture",
                "title": "Fixture source",
                "license_note": "Fixture only; not a claimed source",
            }
        ],
    )
    return database, repo, body


def failure(code, run):
    with pytest.raises(ContentError) as error:
        run()
    assert error.value.code == code


def review(revision, decision="APPROVE"):
    return ReviewRequest(
        expected_revision=revision,
        decision=decision,
        reason="Fixture expert review",
        rubric={
            "key_confirmed": True,
            "source_checked": True,
            "family_checked": True,
            "relevance": 3,
            "clarity": 3,
            "distractor_quality": 3,
        },
    )


def test_question_rbac_and_current_grants(q_setup):
    db, repo, body = q_setup
    for actor in (ADMIN, LEARNER, LOCKED):
        failure("expert_required", lambda: repo.create(actor, body, uuid4()))
    q = repo.create(EXPERT, body, uuid4())
    for actor in (LEARNER, LOCKED):
        failure("content_forbidden", lambda: repo.get(actor, q.id))
        failure("content_forbidden", lambda: repo.listing(actor))
    assert repo.get(ADMIN, q.id).id == q.id
    db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='expert'", (EXPERT,)
    )
    try:
        failure("content_forbidden", lambda: repo.get(EXPERT, q.id))
    finally:
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')", (EXPERT,)
        )


def test_create_update_clone_idempotency_and_revision(q_setup):
    _, repo, body = q_setup
    key = uuid4()
    first = repo.create(EXPERT, body, key)
    assert repo.create(EXPERT, body, key).id == first.id
    other = body.model_copy(update={"stem": "Different fixture"})
    failure("idempotency_conflict", lambda: repo.create(EXPERT, other, key))
    values = body.model_dump(exclude={"family_key"})
    update = QuestionUpdate(**{**values, "stem": "Updated fixture", "expected_revision": 1})
    edited = repo.update(ADMIN, first.id, update, uuid4())
    assert edited.revision == 2 and edited.stem == "Updated fixture"
    failure("revision_conflict", lambda: repo.update(ADMIN, first.id, update, uuid4()))
    copied = repo.clone(ADMIN, edited.id, 2, uuid4())
    assert copied.question_key == edited.question_key and copied.family_key == edited.family_key
    assert copied.version == 2 and copied.revision == 1 and copied.review_status == "DRAFT"
    assert len(copied.references) == 1 and len(copied.history) == 2
    result = repo.listing(
        ADMIN,
        search="Updated",
        skill_id=body.skill_id,
        technology=body.technologies[0],
        level="FRESHER",
        limit=1,
    )
    assert len(result.items) == 1 and result.next_cursor is not None
    assert len(repo.listing(ADMIN, cursor=result.next_cursor, skill_id=body.skill_id).items) == 1


def test_review_is_separate_from_calibration_and_freezes_content(q_setup):
    db, repo, body = q_setup
    q = repo.create(EXPERT, body, uuid4())
    submitted = repo.submit(ADMIN, q.id, 1, uuid4())
    assert submitted.review_status == "IN_REVIEW"
    update = QuestionUpdate(**body.model_dump(exclude={"family_key"}), expected_revision=2)
    failure("question_state_conflict", lambda: repo.update(ADMIN, q.id, update, uuid4()))
    failure("expert_required", lambda: repo.review(ADMIN, q.id, review(2), uuid4()))
    approved = repo.review(EXPERT, q.id, review(2), uuid4())
    assert approved.review_status == "APPROVED" and approved.validation_status == "VALID"
    assert approved.parameters == [] and len(approved.reviews) == 1
    assert approved.revision == 3
    failure(
        "question_state_conflict",
        lambda: repo.update(
            EXPERT, q.id, update.model_copy(update={"expected_revision": 3}), uuid4()
        ),
    )
    with pytest.raises(DatabaseUnavailable):
        with Database(db, "tn_content").transaction(EXPERT) as c:
            c.execute(
                "update app_private.question_versions set explanation='forged' where id=%s", (q.id,)
            )
    with pytest.raises(DatabaseUnavailable):
        with Database(db, "tn_content").transaction(EXPERT) as c:
            c.execute(
                "delete from app_private.question_sources where question_version_id=%s", (q.id,)
            )
    clone = repo.clone(EXPERT, q.id, 3, uuid4())
    assert clone.review_status == "DRAFT" and clone.parameters == [] and len(clone.references) == 1
    retired = repo.retire(ADMIN, q.id, 3, uuid4())
    assert retired.retired_at is not None
    failure("question_state_conflict", lambda: repo.submit(EXPERT, q.id, 3, uuid4()))


def test_revision_decision_replay_and_audit_rollback(q_setup):
    db, repo, body = q_setup
    q = repo.create(EXPERT, body, uuid4())
    q = repo.submit(EXPERT, q.id, 1, uuid4())
    key = uuid4()
    revised = repo.review(EXPERT, q.id, review(q.revision, "REVISE"), key)
    assert repo.review(EXPERT, q.id, review(q.revision, "REVISE"), key).id == q.id
    assert len(repo.get(EXPERT, q.id).reviews) == 1
    update = QuestionUpdate(
        **body.model_dump(exclude={"family_key"}), expected_revision=revised.revision
    )
    assert repo.update(ADMIN, q.id, update, uuid4()).review_status == "DRAFT"
    before = db.scalar("select count(*) as id from app_private.question_versions")
    db.fail_audit = True
    try:
        failure("content_constraint", lambda: repo.create(EXPERT, body, uuid4()))
    finally:
        db.fail_audit = False
    assert db.scalar("select count(*) as id from app_private.question_versions") == before


def test_question_http_does_not_expose_keys_to_learner(q_setup):
    _, repo, body = q_setup
    q = repo.create(EXPERT, body, uuid4())
    app = create_app(Settings(_env_file=None))
    app.state.question_repository = repo
    with TestClient(app) as client:
        assert client.get("/v1/admin/questions/" + str(q.id)).status_code == 401
        app.dependency_overrides[get_current_user] = lambda: Principal(
            LEARNER, uuid4(), None, None, None
        )
        response = client.get("/v1/admin/questions/" + str(q.id))
        assert response.status_code == 403 and "correct_option" not in response.text
        assert client.get("/v1/questions/" + str(q.id)).status_code == 404
        app.dependency_overrides[get_current_user] = lambda: Principal(
            EXPERT, uuid4(), None, None, None
        )
        response = client.get("/v1/admin/questions/" + str(q.id))
        assert response.status_code == 200 and response.headers["cache-control"] == "no-store"
        assert "correct_option" in response.json()
        assert "correct_option" not in client.get("/v1/admin/questions").json()["items"][0]
        invalid = body.model_dump(mode="json")
        invalid["correct_option"] = "missing"
        assert (
            client.post(
                "/v1/admin/questions", json=invalid, headers={"Idempotency-Key": str(uuid4())}
            ).status_code
            == 422
        )


def test_sql_review_null_or_string_confirmations_cannot_forge_approval(q_setup):
    from psycopg.types.json import Jsonb

    db, repo, body = q_setup
    q = repo.create(EXPERT, body, uuid4())
    q = repo.submit(EXPERT, q.id, q.revision, uuid4())
    for value in (None, "true", False):
        with pytest.raises(DatabaseUnavailable):
            with Database(db, "tn_content").transaction(EXPERT) as c:
                c.execute(
                    """insert into app_private.question_reviews
                    (question_version_id,reviewer_id,decision,reason,question_revision,rubric)
                    values(%s,%s,'APPROVE','fixture-only',%s,%s)""",
                    (
                        q.id,
                        EXPERT,
                        q.revision,
                        Jsonb(
                            {"key_confirmed": value, "source_checked": True, "family_checked": True}
                        ),
                    ),
                )
    assert repo.get(EXPERT, q.id).review_status == "IN_REVIEW"
    assert not repo.get(EXPERT, q.id).reviews

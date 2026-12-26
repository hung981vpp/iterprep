import shutil
from pathlib import Path
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from pg_support import Bridge, Database
from psycopg.errors import CheckViolation

from app.content.authoring_repository import ContentError, ContentRepository
from app.content.authoring_schemas import (
    ExpectedRevision,
    FrameworkCreate,
    FrameworkUpdate,
    PublicationRequest,
    SkillCreate,
    SkillUpdate,
    TechnologyCreate,
    TechnologyUpdate,
)
from app.content.repository import CareerRepository
from app.core.database import DatabaseUnavailable
from app.core.settings import Settings
from app.identity.dependencies import get_current_user
from app.identity.principal import Principal
from app.main import create_app

EXPERT, ADMIN, LEARNER, LOCKED = (uuid4() for _ in range(4))
ROOT = Path(__file__).resolve().parents[3]


@pytest.fixture(scope="module")
def database():
    if (
        not shutil.which("node")
        or not (ROOT / "supabase/checks/node_modules/@electric-sql/pglite").exists()
    ):
        pytest.skip("Install supabase/checks dependencies for PostgreSQL tests")
    db = Bridge()
    try:
        for user in (EXPERT, ADMIN, LEARNER, LOCKED):
            db.execute("insert into auth.users(id) values(%s)", (user,))
        for user, role in ((EXPERT, "expert"), (ADMIN, "admin"), (LOCKED, "expert")):
            db.execute(
                "insert into app_private.user_roles(user_id,role_code) values(%s,%s)", (user, role)
            )
        db.execute("update public.profiles set account_status='LOCKED' where id=%s", (LOCKED,))
        yield db
    finally:
        db.close()


@pytest.fixture
def setup(database):
    repo = ContentRepository(Database(database, "tn_content"))
    suffix = uuid4().hex
    tech = repo.create_technology(
        EXPERT, TechnologyCreate(code="tech_" + suffix, name="Fixture technology")
    )
    skill = repo.create_skill(EXPERT, SkillCreate(code="skill_" + suffix, name="Fixture skill"))
    role = UUID(next(r["id"] for r in repo.roles(EXPERT) if r["code"] == "backend_developer"))
    draft = FrameworkCreate(
        career_role_id=role,
        technology=tech.code,
        level="FRESHER",
        skills=[{"skill_id": skill.id, "weight": 1, "target_theta": 0}],
    )
    return database, repo, draft, tech, skill


def expect_error(code, run, status=None):
    with pytest.raises(ContentError) as error:
        run()
    assert error.value.code == code
    if status:
        assert error.value.status == status
    return error.value


def publish(repo, record):
    return repo.publish(
        EXPERT,
        record.id,
        PublicationRequest(
            expected_revision=record.revision, approval_note="fixture-only; not production evidence"
        ),
    )


def test_editor_permissions_are_current_db_roles_not_a_client_flag(setup):
    db, repo, draft, _, _ = setup
    for user in (LEARNER, LOCKED):
        expect_error("content_forbidden", lambda: repo.create_framework(user, draft, uuid4()), 403)
        expect_error("content_forbidden", lambda: repo.roles(user), 403)
    frame = repo.create_framework(ADMIN, draft, uuid4())
    expect_error(
        "expert_required",
        lambda: repo.publish(
            ADMIN, frame.id, PublicationRequest(expected_revision=1, approval_note="Not an expert")
        ),
        403,
    )
    db.execute(
        "delete from app_private.user_roles where user_id=%s and role_code='expert'", (EXPERT,)
    )
    try:
        expect_error("content_forbidden", lambda: repo.roles(EXPERT), 403)
    finally:
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')", (EXPERT,)
        )
    assert publish(repo, frame).approved_by == EXPERT


def test_catalog_crud_pagination_inactive_and_conflicts(setup):
    _, repo, _, tech, skill = setup
    assert (
        repo.update_technology(ADMIN, tech.code, TechnologyUpdate(name="Updated")).name == "Updated"
    )
    assert not repo.update_technology(ADMIN, tech.code, TechnologyUpdate(is_active=False)).is_active
    page = repo.technologies(ADMIN, 1, None, None)
    assert len(page.items) == 1 and page.next_cursor
    assert len(repo.technologies(ADMIN, 1, page.next_cursor, None).items) == 1
    assert all(not r.is_active for r in repo.technologies(ADMIN, 100, None, False).items)
    result = repo.update_skill(
        ADMIN,
        skill.id,
        SkillUpdate(description="Changed", misconceptions=["Fixture misconception"]),
    )
    assert result.description == "Changed" and result.misconceptions == ["Fixture misconception"]
    assert repo.update_skill(EXPERT, skill.id, SkillUpdate(description=None)).description is None
    expect_error(
        "content_conflict",
        lambda: repo.create_skill(EXPERT, SkillCreate(code=skill.code, name="Duplicate")),
        409,
    )
    expect_error(
        "technology_not_found",
        lambda: repo.update_technology(EXPERT, "missing", TechnologyUpdate(name="x")),
        404,
    )
    expect_error(
        "skill_not_found", lambda: repo.update_skill(EXPERT, uuid4(), SkillUpdate(name="x")), 404
    )


def test_technology_description_round_trips_preserves_omitted_and_clears(setup):
    db, repo, _, _, _ = setup
    code = "desc_" + uuid4().hex
    created = repo.create_technology(
        EXPERT, TechnologyCreate(code=code, name="Fixture", description="First line\nSecond line")
    )
    assert created.description == "First line\nSecond line"
    renamed = repo.update_technology(EXPERT, code, TechnologyUpdate(name="Renamed"))
    assert renamed.description == created.description
    assert (
        next(t for t in repo.technologies(EXPERT, 100, None, None).items if t.code == code)
        == renamed
    )
    assert (
        repo.update_technology(EXPERT, code, TechnologyUpdate(description=None)).description is None
    )
    events = db.execute(
        "select details from app_private.audit_events where entity_type='technologies' "
        "and action='content.technology.update' and details->>'code'=%s order by created_at,id",
        (code,),
    ).fetchall()
    assert any(event["details"]["fields"] == ["description"] for event in events)
    with pytest.raises(CheckViolation):
        db.execute(
            "update app_private.technologies set description=%s where code=%s", ("x" * 4001, code)
        )


def test_framework_creation_and_clone_are_idempotent_and_versioned(setup):
    _, repo, draft, _, _ = setup
    key = uuid4()
    first = repo.create_framework(EXPERT, draft, key)
    assert first.revision == 1 and first.version == 1 and first.created_by == EXPERT
    assert repo.create_framework(EXPERT, draft, key) == first
    different = draft.model_copy(update={"level": "INTERN"})
    expect_error("idempotency_conflict", lambda: repo.create_framework(EXPERT, different, key), 409)
    key2 = uuid4()
    cloned = repo.create_framework(
        ADMIN, ExpectedRevision(expected_revision=1), key2, source=first.id
    )
    assert cloned.version == 2 and cloned.id != first.id and cloned.created_by == ADMIN
    assert cloned.status == "DRAFT" and cloned.approved_by is None
    assert (
        repo.create_framework(ADMIN, ExpectedRevision(expected_revision=1), key2, source=first.id)
        == cloned
    )
    assert repo.framework(EXPERT, first.id).revision == 1
    page = repo.frameworks(
        EXPERT, 1, None, "DRAFT", draft.career_role_id, draft.level, draft.technology
    )
    assert len(page.items) == 1 and page.next_cursor
    assert (
        len(
            repo.frameworks(
                EXPERT,
                1,
                page.next_cursor,
                "DRAFT",
                draft.career_role_id,
                draft.level,
                draft.technology,
            ).items
        )
        == 1
    )


def test_draft_updates_are_atomic_and_reject_stale_revisions(setup):
    _, repo, draft, _, _ = setup
    frame = repo.create_framework(EXPERT, draft, uuid4())
    updated = repo.update_framework(
        ADMIN, frame.id, FrameworkUpdate(expected_revision=1, skills=[])
    )
    assert updated.revision == 2 and not updated.skills
    expect_error(
        "revision_conflict",
        lambda: repo.update_framework(
            EXPERT, frame.id, FrameworkUpdate(expected_revision=1, skills=draft.skills)
        ),
        409,
    )
    expect_error(
        "unknown_skill",
        lambda: repo.update_framework(
            EXPERT,
            frame.id,
            FrameworkUpdate(
                expected_revision=2, skills=[{"skill_id": uuid4(), "weight": 1, "target_theta": 0}]
            ),
        ),
        422,
    )
    assert repo.framework(EXPERT, frame.id) == updated
    check = repo.publication_check(EXPERT, frame.id)
    assert not check.ready and check.issues[0].code == "empty_framework"
    expect_error("publication_not_ready", lambda: publish(repo, updated), 422)
    expect_error("revision_conflict", lambda: repo.delete_framework(EXPERT, frame.id, 1), 409)
    repo.delete_framework(EXPERT, frame.id, 2)
    expect_error("framework_not_found", lambda: repo.framework(EXPERT, frame.id), 404)


def test_publication_preserves_history_and_freezes_measurement_and_taxonomy(setup):
    db, repo, draft, tech, skill = setup
    frame = repo.create_framework(EXPERT, draft, uuid4())
    assert repo.publication_check(ADMIN, frame.id).ready
    live = publish(repo, frame)
    assert live.status == "PUBLISHED" and live.revision == 2 and live.published_at
    assert live.approved_by == EXPERT and "fixture-only" in live.approval_note
    career = CareerRepository(Database(db, "tn_learning"))
    goal = career.select_goal(LEARNER, frame.id, uuid4())
    assert career.framework(LEARNER, frame.id).version == 1
    expect_error(
        "framework_state_conflict",
        lambda: repo.update_framework(
            EXPERT, frame.id, FrameworkUpdate(expected_revision=2, skills=[])
        ),
        409,
    )
    expect_error(
        "framework_state_conflict", lambda: repo.delete_framework(EXPERT, frame.id, 2), 409
    )
    expect_error(
        "content_constraint",
        lambda: repo.update_skill(EXPERT, skill.id, SkillUpdate(name="Meaning changed")),
        409,
    )
    expect_error(
        "content_constraint",
        lambda: repo.update_technology(EXPERT, tech.code, TechnologyUpdate(is_active=False)),
        409,
    )
    expect_error(
        "content_constraint",
        lambda: repo.update_technology(EXPERT, tech.code, TechnologyUpdate(description="Changed")),
        409,
    )
    with pytest.raises(DatabaseUnavailable):
        with Database(db, "tn_content").transaction(EXPERT) as c:
            c.execute(
                "update app_private.framework_skills set weight=2 where framework_id=%s",
                (frame.id,),
            )
    retired = repo.retire(ADMIN, frame.id, 2)
    assert (
        retired.status == "RETIRED"
        and retired.revision == 2
        and retired.approval_note == live.approval_note
    )
    expect_error(
        "content_constraint",
        lambda: repo.update_skill(EXPERT, skill.id, SkillUpdate(description="New meaning")),
        409,
    )
    expect_error(
        "content_constraint",
        lambda: repo.update_technology(EXPERT, tech.code, TechnologyUpdate(description="Changed")),
        409,
    )
    assert not repo.update_skill(EXPERT, skill.id, SkillUpdate(is_active=False)).is_active
    assert any(g.id == goal.id for g in career.goals(LEARNER, 100, None).items)


def test_only_one_published_version_and_explicit_retirement(setup):
    _, repo, draft, _, _ = setup
    first = publish(repo, repo.create_framework(EXPERT, draft, uuid4()))
    second = repo.create_framework(
        EXPERT, ExpectedRevision(expected_revision=2), uuid4(), source=first.id
    )
    report = repo.publication_check(EXPERT, second.id)
    assert not report.ready and "published_version_exists" in {i.code for i in report.issues}
    expect_error("publication_not_ready", lambda: publish(repo, second), 422)
    repo.retire(EXPERT, first.id, 2)
    assert publish(repo, second).version == 2


def test_publication_check_identifies_inactive_dependencies(setup):
    _, repo, draft, tech, skill = setup
    frame = repo.create_framework(EXPERT, draft, uuid4())
    repo.update_skill(EXPERT, skill.id, SkillUpdate(is_active=False))
    repo.update_technology(EXPERT, tech.code, TechnologyUpdate(is_active=False))
    check = repo.publication_check(EXPERT, frame.id)
    assert {i.code for i in check.issues} == {"inactive_skill", "inactive_technology"}
    assert any(i.skill_id == skill.id for i in check.issues)
    expect_error("publication_not_ready", lambda: publish(repo, frame), 422)


def test_catalog_audit_failure_rolls_back_the_write(setup):
    db, repo, _, tech, _ = setup
    db.fail_audit = True
    try:
        expect_error(
            "content_constraint",
            lambda: repo.update_technology(EXPERT, tech.code, TechnologyUpdate(name="Uncommitted")),
            409,
        )
    finally:
        db.fail_audit = False
    assert (
        next(
            t for t in repo.technologies(EXPERT, 100, None, None).items if t.code == tech.code
        ).name
        == "Fixture technology"
    )


def test_content_http_uses_schema_validation_and_real_repository(setup):
    _, repo, draft, _, _ = setup
    app = create_app(Settings(_env_file=None))
    app.state.content_repository = repo
    app.dependency_overrides[get_current_user] = lambda: Principal(
        EXPERT, uuid4(), None, None, None
    )
    base = "/v1/admin/content"
    with TestClient(app) as client:
        technology_code = "http_" + uuid4().hex
        created = client.post(
            base + "/technologies",
            json={
                "code": technology_code,
                "name": "Fixture",
                "description": "Synthetic description",
            },
        )
        assert created.status_code == 201
        assert created.json()["description"] == "Synthetic description"
        items = client.get(base + "/technologies", params={"limit": 100}).json()["items"]
        assert next(t for t in items if t["code"] == technology_code)["description"] == (
            "Synthetic description"
        )
        cleared = client.patch(
            base + "/technologies/" + technology_code, json={"description": None}
        )
        assert cleared.status_code == 200 and cleared.json()["description"] is None
        response = client.post(
            base + "/frameworks",
            json=draft.model_dump(mode="json"),
            headers={"Idempotency-Key": str(uuid4())},
        )
        assert response.status_code == 201
        identifier = response.json()["id"]
        assert client.get(base + "/frameworks/" + identifier).headers["cache-control"] == "no-store"
        assert client.get(base + "/frameworks/" + identifier + "/publication-check").json()["ready"]
        response = client.post(
            base + "/frameworks/" + identifier + "/publish",
            json={"expected_revision": 1, "approval_note": "fixture-only"},
        )
        assert response.status_code == 200 and response.json()["approved_by"] == str(EXPERT)
        assert (
            client.put(
                base + "/frameworks/" + identifier + "/skills",
                json={"expected_revision": 2, "skills": []},
            ).status_code
            == 409
        )
        assert (
            client.post(base + "/frameworks", json=draft.model_dump(mode="json")).status_code == 422
        )
        assert (
            client.post(
                base + "/skills", json={"code": "valid", "name": "Name", "roles": ["admin"]}
            ).status_code
            == 422
        )
        app.state.content_repository = None
        assert client.get(base + "/skills").status_code == 503

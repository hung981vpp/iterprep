"""Run actual repository SQL against disposable PostgreSQL/PGlite with real RLS.

Install supabase/checks dependencies with npm ci first; CI does this explicitly.
This is not a network, concurrent-connection, or Supabase Auth integration test.
"""

import shutil
from pathlib import Path
from uuid import UUID, uuid4

import pytest
from pg_support import Bridge, Database

from app.content.repository import CareerError, CareerRepository
from app.core.database import DatabaseUnavailable
from app.identity.repository import PostgresAccountRepository

ROOT = Path(__file__).resolve().parents[3]
ALICE, BOB, EXPERT = (uuid4() for _ in range(3))


@pytest.fixture(scope="module")
def store():
    if (
        not shutil.which("node")
        or not (ROOT / "supabase/checks/node_modules/@electric-sql/pglite").exists()
    ):
        pytest.skip("Install supabase/checks dependencies to run PostgreSQL integration tests")
    db = Bridge()
    for user in (ALICE, BOB, EXPERT):
        db.execute("insert into auth.users(id) values(%s)", (user,))
    db.execute(
        "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')", (EXPERT,)
    )
    db.execute("insert into app_private.technologies(code,name) values('python','Python')")
    skill = db.scalar("insert into app_private.skills(code,name) values('sql','SQL') returning id")
    frameworks = []
    for version in (1, 2, 3):
        framework = db.scalar(
            """insert into app_private.frameworks
            (career_role_id,level,technology,version,created_by)
            select id,%s,'python',%s,%s from app_private.career_roles
            where code='backend_developer' returning id""",
            ("JUNIOR" if version == 2 else "FRESHER", version, EXPERT),
        )
        db.execute(
            "insert into app_private.framework_skills values(%s,%s,1,0,true)", (framework, skill)
        )
        if version != 3:
            db.execute(
                "update app_private.frameworks set status='PUBLISHED',published_at=now(),"
                "approved_by=%s,approval_note='fixture-only' "
                "where id=%s",
                (EXPERT, framework),
            )
        frameworks.append(UUID(framework))
    yield db, CareerRepository(Database(db, "tn_learning")), frameworks
    db.close()


def test_catalog_filters_drafts_and_paginates_published_frameworks(store):
    _, repo, frameworks = store
    page = repo.frameworks(ALICE, 1, None, None, None, None)
    assert len(page.items) == 1 and page.next_cursor
    second = repo.frameworks(ALICE, 1, page.next_cursor, None, None, None)
    assert second.next_cursor is None
    assert {page.items[0].id, second.items[0].id} == set(frameworks[:2])
    assert page.items[0].skills[0].name == "SQL"
    assert repo.frameworks(ALICE, 100, None, None, "INTERN", None).items == []
    assert len(repo.roles(ALICE)) == 5
    assert repo.technologies(ALICE)[0].code == "python"
    with pytest.raises(CareerError) as error:
        repo.framework(ALICE, frameworks[2])
    assert error.value.status == 404


def test_goal_retries_switch_history_and_conflicting_key(store):
    db, repo, frameworks = store
    first, second, _ = frameworks
    key = uuid4()
    selected = repo.select_goal(ALICE, first, key)
    assert repo.select_goal(ALICE, first, key) == selected
    with pytest.raises(CareerError) as error:
        repo.select_goal(ALICE, second, key)
    assert error.value.status == 409
    other = repo.select_goal(ALICE, second, uuid4())
    assert repo.select_goal(ALICE, first, key) == selected  # Stable receipt, no new selection.
    history = repo.goals(ALICE, 100, None).items
    assert len(history) == 2 and [g.id for g in history if g.is_current] == [other.id]
    assert repo.goals(BOB, 100, None).items == []
    with pytest.raises(CareerError) as error:
        repo.goals(BOB, 1, other.id)
    assert error.value.code == "invalid_cursor"
    page = repo.goals(ALICE, 1, None)
    assert page.next_cursor and len(repo.goals(ALICE, 1, page.next_cursor).items) == 1
    assert repo.select_goal(ALICE, first, uuid4()).id == selected.id  # Existing history reused.
    assert db.scalar("select count(*)::int as id from app_private.learner_goals") == 2


def test_write_failure_rolls_back_current_goal_receipt_and_audit(store):
    db, repo, frameworks = store
    before = repo.goals(ALICE, 100, None)
    key = uuid4()
    db.fail_audit = True
    try:
        with pytest.raises(DatabaseUnavailable):
            repo.select_goal(ALICE, frameworks[1], key)
    finally:
        db.fail_audit = False
    assert repo.goals(ALICE, 100, None) == before
    assert (
        db.scalar(
            "select count(*)::int as id from app_private.request_receipts where idempotency_key=%s",
            (key,),
        )
        == 0
    )


def test_retired_framework_visible_in_history_but_cannot_be_new_selection(store):
    db, repo, frameworks = store
    db.execute("update app_private.frameworks set status='RETIRED' where id=%s", (frameworks[1],))
    assert len(repo.goals(ALICE, 100, None).items) == 2
    with pytest.raises(CareerError) as error:
        repo.select_goal(ALICE, frameworks[1], uuid4())
    assert error.value.status == 404


def test_profile_update_is_owner_only_and_locked_users_lose_access(store):
    db, repo, _ = store
    identity = PostgresAccountRepository(Database(db, "tn_identity"))
    assert identity.update_name(ALICE, "New name").display_name == "New name"
    db.fail_audit = True
    try:
        with pytest.raises(DatabaseUnavailable):
            identity.update_name(ALICE, "Uncommitted name")
    finally:
        db.fail_audit = False
    assert identity.get(ALICE).display_name == "New name"
    db.execute("update public.profiles set account_status='LOCKED' where id=%s", (ALICE,))
    assert identity.update_name(ALICE, "Blocked name").display_name == "New name"
    with pytest.raises(CareerError) as error:
        repo.goals(ALICE, 100, None)
    assert error.value.status == 403
    with Database(db, "tn_identity").transaction(BOB) as c:
        assert c.execute("select id from public.profiles where id=%s", (ALICE,)).fetchall() == []

"""Execute proposed read-only operator SQL only in disposable PGlite, never Cloud."""

from pathlib import Path

import pytest
from pg_support import Bridge

ROOT = Path(__file__).resolve().parents[3]


@pytest.mark.parametrize(
    "filename",
    [
        "staging-readonly-inventory.sql",
        "staging-readonly-readiness.sql",
    ],
)
def test_operator_queries_are_read_only_and_execute_against_current_schema(filename):
    db = Bridge()
    try:
        db.execute("create schema supabase_migrations")
        db.execute("create table supabase_migrations.schema_migrations(version text primary key)")
        versions = [
            p.name.split("_", 1)[0] for p in sorted((ROOT / "supabase/migrations").glob("*.sql"))
        ]
        assert len(versions) == 24
        # Only the test harness writes synthetic migration metadata; the inspected SQL never does.
        for version in versions[:-1]:
            db.execute("insert into supabase_migrations.schema_migrations values(%s)", (version,))
        db.execute("insert into supabase_migrations.schema_migrations values('99999999999999')")
        before = db.scalar("select count(*) id from app_private.audit_events")
        raw = (ROOT / "docs/operations" / filename).read_text(encoding="utf-8")
        sql = chr(10).join(line.split("--", 1)[0] for line in raw.splitlines())
        commands = [s.strip() for s in sql.split(";") if s.strip()]
        assert commands[0].lower() == "begin isolation level repeatable read read only"
        assert commands[-1].lower() == "rollback"
        rows = []
        for command in commands:
            assert command.lower().startswith(
                ("begin ", "set local ", "select ", "with ", "rollback")
            )
            rows.extend(db.execute(command).fetchall())
        assert db.scalar("select count(*) id from app_private.audit_events") == before
        if filename.endswith("inventory.sql"):
            reconciled = [r for r in rows if "reconciliation" in r]
            assert len(reconciled) == 25
            assert [
                r["version"] for r in reconciled if r["reconciliation"] == "MISSING_REMOTE"
            ] == [versions[-1]]
            assert [
                r["version"] for r in reconciled if r["reconciliation"] == "UNEXPECTED_REMOTE"
            ] == ["99999999999999"]
            logins = [r for r in rows if "memberships" in r]
            assert len(logins) == 10 and all(r["exists"] for r in logins)
            assert all(not r["rolsuper"] and not r["rolbypassrls"] for r in logins)
    finally:
        db.close()

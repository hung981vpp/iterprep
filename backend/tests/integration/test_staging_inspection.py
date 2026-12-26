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
        assert len(versions) == 28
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
            assert len(reconciled) == len(versions) + 1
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


def test_cloud_rollout_scope_is_derived_from_unchanged_migrations():
    import sys

    sys.path.insert(0, str(ROOT / "scripts"))
    from cloud_rollout_catalog import source_scope

    scope = source_scope()
    assert len(scope["function_names"]) == 80
    assert "rag_ingest" in scope["function_names"]
    assert {r["to"] for r in scope["renames"]} == {
        "persist_ai_candidate_legacy",
        "rag_config_core",
        "rag_provider_legacy",
        "rag_provider_history_legacy",
        "rag_guards_core",
        "rag_original_lineage_core",
    }
    assert {(r["from"], r["to"]) for r in scope["renames"]} == {
        ("persist_ai_candidate", "persist_ai_candidate_legacy"),
        ("rag_config", "rag_config_core"),
        ("rag_provider", "rag_provider_legacy"),
        ("rag_provider_history", "rag_provider_history_legacy"),
        ("rag_guards", "rag_guards_core"),
        ("rag_original_lineage", "rag_original_lineage_core"),
    }
    assert all(";" not in r["arguments"] for r in scope["renames"])
    assert len(scope["explicit_index_names"]) == 71


def test_cloud_rollout_rehearsal_rejects_non_disposable_or_external_targets():
    import sys

    sys.path.insert(0, str(ROOT / "scripts"))
    from cloud_rollout_rehearsal import validate_target

    for dsn, disposable in [
        ("postgresql://postgres@db.yfckoueypahwxajjhqmb.supabase.co:5432/postgres", True),
        ("postgresql://postgres@127.0.0.1:5432/postgres", True),
        ("postgresql://postgres@127.0.0.1:55434/postgres", False),
        ("postgresql://postgres:secret@127.0.0.1:55434/postgres", True),
        ("postgresql://postgres@127.0.0.1:55434/postgres?host=example.com", True),
    ]:
        with pytest.raises(ValueError, match="Only disposable"):
            validate_target(dsn, disposable)
    validate_target("postgresql://postgres@127.0.0.1:55434/postgres", True)


def test_generated_cloud_blocks_match_catalog_and_stay_read_only(monkeypatch):
    import json
    import sys

    sys.path.insert(0, str(ROOT / "scripts"))
    import cloud_rollout_catalog
    from cloud_rollout_catalog import CATALOG, MANIFEST, generate

    # These immutable artifacts describe the original 18 -> 24 rollout, not
    # the current inventory. Keep its original generator/evidence hashes and
    # source_scope() verification of each approved migration's real Git bytes.
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    cutoff = max(m["version"] for m in manifest["migrations"])
    check_output = cloud_rollout_catalog.subprocess.check_output

    def historical_tree(args, **kwargs):
        output = check_output(args, **kwargs)
        if args[:3] == ["git", "ls-tree", "-r"]:
            paths = [
                p for p in output.decode().splitlines() if Path(p).name.split("_", 1)[0] <= cutoff
            ]
            assert len(paths) == manifest["source_migration_count"] == 24
            return ("\n".join(paths) + "\n").encode()
        return output

    monkeypatch.setattr(cloud_rollout_catalog.subprocess, "check_output", historical_tree)

    generated = generate(json.loads(CATALOG.read_text(encoding="utf-8")))
    for filename, text in generated.items():
        assert (ROOT / filename).read_text(encoding="utf-8") == text
        blocks = text.split("-- BLOCK ")[1:]
        assert len(blocks) == (13 if filename.endswith("preflight.sql") else 12)
        for block in blocks:
            assert "-- EXPECT:" in block and "-- STOP:" in block
            commands = block[block.index("begin isolation") :].split(";")
            commands = [c.strip() for c in commands if c.strip()]
            assert commands[0] == "begin isolation level repeatable read read only"
            assert commands[1] == "set local statement_timeout='10s'"
            assert commands[-1] == "rollback"
            assert all(
                c.split(maxsplit=1)[0].lower() in {"begin", "set", "select", "with", "rollback"}
                for c in commands
            )


def test_historical_rollout_generator_still_rejects_current_expanded_scope():
    import json
    import sys

    sys.path.insert(0, str(ROOT / "scripts"))
    from cloud_rollout_catalog import CATALOG, generate

    with pytest.raises(ValueError, match="Approved 24-version scope changed"):
        generate(json.loads(CATALOG.read_text(encoding="utf-8")))


def test_catalog_rejects_missing_created_or_renamed_function():
    import copy
    import json
    import sys

    sys.path.insert(0, str(ROOT / "scripts"))
    from cloud_rollout_catalog import CATALOG, generate

    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    changed = copy.deepcopy(catalog)
    changed["final"]["functions"] = [
        row
        for row in changed["final"]["functions"]
        if not row["key"].startswith("app_private.rag_ingest(")
    ]
    with pytest.raises(ValueError, match="omits a created or renamed"):
        generate(changed)


def test_cloud_rollout_evidence_manifest_matches_safe_artifacts():
    import hashlib
    import json

    manifest = json.loads(
        (ROOT / "docs/operations/cloud-rollout-evidence-manifest.json").read_text()
    )
    for filename, expected in manifest["files"].items():
        content = (ROOT / filename).read_bytes().replace(b"\r\n", b"\n")
        assert hashlib.sha256(content).hexdigest() == expected, filename
    report = json.loads((ROOT / "docs/operations/cloud-rollout-rehearsal-report.json").read_text())
    assert report["result"] == "PASS" and len(report["stages"]) == 7
    assert report["preflight_blocks_executed"] == 13
    assert report["postflight_blocks_executed"] == 12
    assert report["exact_image"].startswith("NOT_RUN")
    assert report["live_provider_calls"] == report["hosted_connections"] == 0

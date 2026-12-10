import hashlib
import json
from pathlib import Path

import pytest
from pg_support import Database
from test_content_postgres import ADMIN, database  # noqa: F401

from app.content.authoring_repository import ContentError
from app.questions.importer import QuestionImportRepository, load_bundle

ROOT = Path(__file__).resolve().parents[3]


def fixture_items():
    baseline = []
    new = []
    for skill in ["PYTHON", "OOP", "SQL", "HTTP", "API", "SECURITY"]:
        for i in range(1, 13):
            item = {
                "question_id": f"Q-{skill}-{i:02}",
                "question_family_id": f"F-{skill}-{(i + 1) // 2 if i <= 8 else i - 4}",
                "skill_id": skill,
                "knowledge_objective": "Fixture only, not a research-bank item",
                "stem_vi": f"Fixture only {skill} {i}: choose alpha.",
                "options": {"A": "alpha", "B": "beta", "C": "gamma", "D": "delta"},
                "correct_answer": "A",
                "explanation_correct": "Fixture only alpha",
                "explanation_distractors": {k: "Fixture only" for k in "ABCD"},
                "misconception_tags": {k: "fixture_label" for k in "BCD"},
                "source_name": "Fixture source",
                "source_url": "https://example.invalid/fixture",
                "expected_difficulty": "Fixture only",
                "review_status": "UNREVIEWED",
                "irt_parameters": None,
                "data_class": "AI_AUTHORED_CANDIDATE",
                "language": "vi",
            }
            (baseline if i <= 8 else new).append(item)
    return baseline, new


def bundle(tmp_path, version="0.3", items=None):
    base, new = fixture_items()
    items = items if items is not None else base + (new if version != "0.2.1" else [])
    directory = tmp_path / version
    directory.mkdir(exist_ok=True)
    items = [{**q, "stem_vi": q["stem_vi"] + " " + tmp_path.name} for q in items]
    data = json.dumps(items, ensure_ascii=False).encode()
    (directory / "bank.json").write_bytes(data)
    manifest = {
        "package_name": "fixture-" + tmp_path.name,
        "version": version,
        "question_file": "bank.json",
        "sha256": hashlib.sha256(data).hexdigest(),
        "item_count": len(items),
        "data_class": "AI_AUTHORED_CANDIDATE",
        "provenance": {"fixture_only": True},
    }
    (directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    return directory / "manifest.json"


@pytest.fixture
def import_setup(database):  # noqa: F811 - imported pytest fixture
    db = database
    db.execute(
        "insert into app_private.technologies(code,name) "
        "values('python','Python') on conflict do nothing"
    )
    mapping = json.loads(
        (ROOT / "research/mappings/competency-v0.3.json").read_text(encoding="utf-8")
    )
    for row in mapping["mappings"]:
        db.execute(
            "insert into app_private.skills(code,name) values(%s,%s) on conflict(code) do nothing",
            (row["operational_code"], "Fixture only " + row["operational_code"]),
        )
    return db, QuestionImportRepository(Database(db, "tn_content"))


def test_import_validates_hash_keys_tags_and_unreviewed_provenance(tmp_path):
    path = bundle(tmp_path)
    manifest, items, issues = load_bundle(path)
    assert len(items) == 72 and not issues
    assert len({q.question_family_id for q in items}) == 48
    wrong = json.loads((path.parent / "bank.json").read_text())
    wrong[0]["correct_answer"] = "missing"
    wrong[1]["irt_parameters"] = {"b": 0}
    path = bundle(tmp_path, items=wrong)
    assert len(load_bundle(path)[2]) >= 2
    manifest = json.loads(path.read_text())
    manifest["sha256"] = "0" * 64
    path.write_text(json.dumps(manifest))
    with pytest.raises(ValueError):
        load_bundle(path)


def test_import_dry_run_rolls_back_all_content_and_provenance(import_setup, tmp_path):
    db, repo = import_setup
    manifest, items, _ = load_bundle(bundle(tmp_path))
    before = db.scalar("select count(*) as id from app_private.question_versions")
    batches = db.scalar("select count(*) as id from app_private.question_import_batches")
    report = repo.import_bank(ADMIN, manifest, items)
    assert not report["applied"] and report["inserted"] == 72
    assert db.scalar("select count(*) as id from app_private.question_versions") == before
    assert db.scalar("select count(*) as id from app_private.question_import_batches") == batches


def test_baseline_to_v03_reuses_48_and_adds_24_without_approval(import_setup, tmp_path):
    db, repo = import_setup
    m, qs, _ = load_bundle(bundle(tmp_path, "0.2.1"))
    old = repo.import_bank(ADMIN, m, qs, apply=True)
    assert old["inserted"] == 48
    m, qs, _ = load_bundle(bundle(tmp_path))
    new = repo.import_bank(ADMIN, m, qs, apply=True)
    assert new["inserted"] == 24 and new["reused"] == 48
    replay = repo.import_bank(ADMIN, m, qs, apply=True)
    assert replay["replayed"] == 72 and replay["inserted"] == 0
    for record in new["questions"]:
        q = repo.get(ADMIN, record["version_id"])
        assert q.review_status == "DRAFT" and q.validation_status == "DRAFT"
        assert q.origin == "AI" and q.data_scope == "RESEARCH" and q.external_batch_id
        assert not q.parameters and not q.reviews
    with pytest.raises(ContentError) as error:
        repo.import_bank(ADMIN, {**m, "sha256": "b" * 64}, qs, apply=True)
    assert error.value.code == "import_version_hash_conflict"


def test_import_audit_failure_rolls_back_mid_transaction(import_setup, tmp_path):
    db, repo = import_setup
    manifest, items, _ = load_bundle(bundle(tmp_path))
    before = db.scalar("select count(*) as id from app_private.question_versions")
    db.fail_audit = True
    try:
        with pytest.raises(ContentError):
            repo.import_bank(ADMIN, manifest, items, apply=True)
    finally:
        db.fail_audit = False
    assert db.scalar("select count(*) as id from app_private.question_versions") == before


def muse_fixture_items():
    base, new = fixture_items()
    items = base + new
    codes = {
        "PYTHON": "python_core",
        "OOP": "python_oop",
        "SQL": "sql_relational",
        "HTTP": "http_rest",
        "API": "backend_api",
        "SECURITY": "auth_security",
    }
    for i, q in enumerate(items):
        q.update(
            repo_skill_id=codes[q["skill_id"]],
            level="FRESHER",
            technology="Fixture technology",
            topic="Fixture topic",
            code_snippet="select 1;" if i == 0 else None,
            difficulty_rationale="Fixture rationale",
            answer_verification_evidence="Fixture claim only",
            family_distinction="Fixture family, not scientific independence",
        )
        if i < 59:
            q.update(content_version="0.3.2", revision_history=["Fixture supplied history only"])
    return items


def test_muse_optional_metadata_roundtrips_without_inventing_history(tmp_path):
    path = bundle(tmp_path, "0.3.2", muse_fixture_items())
    manifest, items, issues = load_bundle(path)
    original = json.loads((path.parent / "bank.json").read_text())
    assert not issues and manifest["version"] == "0.3.2"
    assert [q.source_payload() for q in items] == original
    assert sum("content_version" in q.source_payload() for q in items) == 59
    assert sum("revision_history" not in q.source_payload() for q in items) == 13
    changed = muse_fixture_items()
    changed[0]["repo_skill_id"] = "wrong_mapping"
    with pytest.raises(ValueError, match="skill code"):
        load_bundle(bundle(tmp_path, "0.3.2", changed))


def test_muse_source_snapshot_preserves_whitespace_null_empty_and_missing():
    from app.questions.importer import Candidate

    raw = muse_fixture_items()[0]
    raw["stem_vi"] = "  Fixture with whitespace\n"
    raw["revision_history"] = []
    candidate = Candidate.model_validate(raw)
    assert candidate.source_payload() == raw
    raw["content_version"] = None
    assert Candidate.model_validate(raw).source_payload() == raw
    del raw["content_version"]
    assert "content_version" not in Candidate.model_validate(raw).source_payload()


def test_muse_import_stores_exact_append_only_receipts_and_replays(import_setup, tmp_path):
    from psycopg.types.json import Jsonb

    from app.core.database import DatabaseUnavailable

    db, repo = import_setup
    path = bundle(tmp_path, "0.3.2", muse_fixture_items())
    manifest, items, issues = load_bundle(path)
    assert not issues
    before = db.scalar("select count(*) as id from app_private.question_versions")
    preview = repo.import_bank(ADMIN, manifest, items)
    assert preview["inserted"] == 72 and not preview["applied"]
    assert db.scalar("select count(*) as id from app_private.question_versions") == before
    assert repo.import_bank(ADMIN, manifest, items, apply=True)["inserted"] == 72
    assert repo.import_bank(ADMIN, manifest, items, apply=True)["replayed"] == 72
    stored = db.execute(
        """select i.external_id,i.source_payload from app_private.question_import_items i
        join app_private.question_import_batches b on b.id=i.batch_id
        where b.package_name=%s and b.package_version=%s""",
        (manifest["package_name"], manifest["version"]),
    ).fetchall()
    assert len(stored) == 72
    expected = {q.question_id: q.source_payload() for q in items}
    assert all(row["source_payload"] == expected[row["external_id"]] for row in stored)
    assert sum("content_version" in row["source_payload"] for row in stored) == 59
    assert sum("content_version" not in row["source_payload"] for row in stored) == 13
    with pytest.raises(DatabaseUnavailable):
        with repo.transaction(ADMIN) as c:
            c.execute(
                "update app_private.question_import_items set source_payload=%s", (Jsonb({}),)
            )
    assert db.scalar("select count(*) as id from app_private.question_reviews") == 0
    assert db.scalar("select count(*) as id from app_private.question_parameters") == 0
    # Explicit snippet is supplied independently of the stem, so it must survive projection.
    row = db.execute(
        "select code_snippet,kind from app_private.question_versions where stem=%s",
        (items[0].stem_vi,),
    ).fetchone()
    assert row == {"code_snippet": "select 1;", "kind": "CODE_SINGLE_CHOICE"}


def test_muse_invalid_history_and_unknown_fields_are_not_silently_dropped(tmp_path):
    values = muse_fixture_items()
    values[0]["revision_history"] = [123]
    values[1]["content_version"] = "unrecorded"
    values[2]["unrecognized_provenance"] = "must not disappear"
    _, _, issues = load_bundle(bundle(tmp_path, "0.3.2", values))
    assert len(issues) == 3


def test_independent_supplier_namespace_does_not_merge_same_external_ids(import_setup, tmp_path):
    db, repo = import_setup
    manifest, items, _ = load_bundle(bundle(tmp_path, "0.3.2", muse_fixture_items()))
    first = repo.import_bank(ADMIN, manifest, items, apply=True)
    second = repo.import_bank(
        ADMIN,
        {
            **manifest,
            "package_name": manifest["package_name"] + "-other-supplier",
            "sha256": "f" * 64,
        },
        items,
        apply=True,
    )
    assert first["inserted"] == second["inserted"] == 72
    assert {q["version_id"] for q in first["questions"]}.isdisjoint(
        q["version_id"] for q in second["questions"]
    )


def test_source_payload_sql_constraints_reject_mismatched_identity(import_setup, tmp_path):
    import psycopg
    from psycopg.types.json import Jsonb

    db, repo = import_setup
    manifest, items, _ = load_bundle(bundle(tmp_path, "0.3.2", muse_fixture_items()))
    repo.import_bank(ADMIN, manifest, items, apply=True)
    row = db.execute(
        """select i.batch_id,i.question_version_id from app_private.question_import_items i
        join app_private.question_import_batches b on b.id=i.batch_id
        where b.package_name=%s limit 1""",
        (manifest["package_name"],),
    ).fetchone()
    with pytest.raises(psycopg.errors.CheckViolation):
        db.execute(
            """insert into app_private.question_import_items
            (batch_id,external_id,item_sha256,question_version_id,source_payload)
            values(%s,'fixture-extra',%s,%s,%s)""",
            (
                row["batch_id"],
                "a" * 64,
                row["question_version_id"],
                Jsonb({"question_id": "wrong-id", "data_class": "AI_AUTHORED_CANDIDATE"}),
            ),
        )


def test_source_snapshot_migration_leaves_legacy_receipts_unknown(tmp_path, import_setup):
    from pg_support import Bridge

    # A separate disposable database simulates receipts created before source_payload existed.
    db = Bridge()
    try:
        db.execute("insert into auth.users(id) values(%s)", (ADMIN,))
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'admin')", (ADMIN,)
        )
        db.execute("insert into app_private.technologies(code,name) values('python','Fixture')")
        mapping = json.loads((ROOT / "research/mappings/competency-v0.3.json").read_text())
        for code in {row["operational_code"] for row in mapping["mappings"]}:
            db.execute("insert into app_private.skills(code,name) values(%s,'Fixture')", (code,))
        repo = QuestionImportRepository(Database(db, "tn_content"))
        manifest, items, _ = load_bundle(bundle(tmp_path, "0.2.1"))
        assert repo.import_bank(ADMIN, manifest, items, apply=True)["inserted"] == 48
        db.execute("alter table app_private.question_import_items drop column source_payload")
        migration = (
            ROOT / "supabase/migrations/20261210044136_question_import_source_payload.sql"
        ).read_text()
        ddl = (
            migration[migration.index("alter table") : migration.index("comment on")]
            .strip()
            .rstrip(";")
        )
        db.execute(ddl)
        assert (
            db.scalar(
                "select count(*) as id from app_private.question_import_items "
                "where source_payload is null"
            )
            == 48
        )
        assert repo.import_bank(ADMIN, manifest, items, apply=True)["replayed"] == 48
        assert (
            db.scalar(
                "select count(*) as id from app_private.question_import_items "
                "where source_payload is null"
            )
            == 48
        )
    finally:
        db.close()

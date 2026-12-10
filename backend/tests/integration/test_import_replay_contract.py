"""Safe synthetic fixtures for batch operational replay identity."""

import json
from copy import deepcopy

import pytest
from psycopg.types.json import Jsonb
from test_content_postgres import ADMIN, database  # noqa: F401
from test_question_import import bundle, fixture_items
from test_question_import import import_setup as question_import_setup

from app.content.authoring_repository import ContentError
from app.questions.importer import load_bundle


@pytest.fixture
def contract_setup(database):  # noqa: F811 - imported database fixture
    return question_import_setup.__wrapped__(database)


def setup_bundle(tmp_path):
    base, _ = fixture_items()
    path = bundle(tmp_path, items=base[:1])
    manifest, items, issues = load_bundle(path)
    assert not issues
    return path, manifest, items


def snapshot(db, name):
    return db.execute(
        """select id,provenance from app_private.question_import_batches
        where package_name=%s""",
        (name,),
    ).fetchall(), db.execute(
        """select (select count(*) from app_private.question_import_items) as receipts,
        (select count(*) from app_private.question_versions) as versions,
        (select count(*) from app_private.audit_events) as audits"""
    ).fetchone()


@pytest.mark.parametrize(
    "change",
    [
        {"projection": {"technologies": ["typescript"]}},
        {"provenance": {"fixture_only": True, "supplier": "changed-attribution"}},
        {"lineage": {"parent_package": "a-different-parent"}},
    ],
)
@pytest.mark.parametrize("apply", [False, True])
def test_replay_changed_operational_metadata_is_conflict_and_atomic(
    contract_setup, tmp_path, change, apply
):
    db, repo = contract_setup
    _, manifest, items = setup_bundle(tmp_path)
    assert repo.import_bank(ADMIN, manifest, items, apply=True)["inserted"] == 1
    before = snapshot(db, manifest["package_name"])
    with pytest.raises(ContentError) as error:
        repo.import_bank(ADMIN, {**manifest, **change}, items, apply=apply)
    assert error.value.code == "import_operational_conflict" and error.value.status == 409
    assert snapshot(db, manifest["package_name"]) == before


def test_equivalent_legacy_modern_and_descriptive_edits_replay_without_overwrite(
    contract_setup, tmp_path
):
    db, repo = contract_setup
    path, manifest, items = setup_bundle(tmp_path)
    first = repo.import_bank(ADMIN, manifest, items, apply=True)
    before = snapshot(db, manifest["package_name"])
    raw = json.loads(path.read_text())
    raw.update(
        schema_version=1,
        source_format="external_ai_candidate_json_v1",
        package_version=raw.pop("version"),
        family_count=1,
        projection={"technologies": ["python"]},
        data_scope="RESEARCH",
        description="New descriptive note",
        title="Human-readable package title",
        coverage={"required_skills": ["PYTHON"], "min_per_skill": 1},
    )
    path.write_text(json.dumps(raw))
    modern, modern_items, issues = load_bundle(path)
    assert not issues
    replay = repo.import_bank(ADMIN, modern, modern_items, apply=True)
    assert first["inserted"] == 1 and replay["replayed"] == 1 and replay["inserted"] == 0
    assert snapshot(db, manifest["package_name"]) == before
    stored = before[0][0]["provenance"]
    assert stored["import_contract"]["projection"] == {"technologies": ["python"]}
    assert "description" not in stored  # Never rewrite the original provenance on replay.


def test_pre_contract_batch_uses_stored_legacy_projection_not_incoming_config(
    contract_setup, tmp_path, monkeypatch
):
    db, repo = contract_setup
    path, manifest, items = setup_bundle(tmp_path)
    legacy_original = json.loads(path.read_text())
    original_execute = db.execute

    def legacy_writer(sql, params=()):
        if "insert into app_private.question_import_batches" in sql:
            args = list(params)
            args[3] = Jsonb(legacy_original)
            params = tuple(args)
        return original_execute(sql, params)

    # Emulate an old writer: persisted raw manifest has no server-side contract/default projection.
    with monkeypatch.context() as patch:
        patch.setattr(db, "execute", legacy_writer)
        repo.import_bank(ADMIN, manifest, items, apply=True)
    before = snapshot(db, manifest["package_name"])
    assert "import_contract" not in before[0][0]["provenance"]
    assert repo.import_bank(ADMIN, manifest, items, apply=True)["replayed"] == 1
    with pytest.raises(ContentError, match="import_operational_conflict"):
        repo.import_bank(
            ADMIN,
            {**manifest, "projection": {"technologies": ["typescript"]}},
            items,
            apply=True,
        )
    assert snapshot(db, manifest["package_name"]) == before


@pytest.mark.parametrize("legacy", [False, True])
def test_mapping_change_is_not_replay(contract_setup, tmp_path, monkeypatch, legacy):
    import app.questions.importer as importer

    db, repo = contract_setup
    _, manifest, items = setup_bundle(tmp_path)
    original_execute = db.execute

    def legacy_writer(sql, params=()):
        if "insert into app_private.question_import_batches" in sql:
            args = list(params)
            value = dict(args[3].obj)
            value.pop("import_contract", None)
            args[3] = Jsonb(value)
            params = tuple(args)
        return original_execute(sql, params)

    with monkeypatch.context() as patch:
        if legacy:
            patch.setattr(db, "execute", legacy_writer)
        repo.import_bank(ADMIN, manifest, items, apply=True)
    before = snapshot(db, manifest["package_name"])
    original = importer.ROOT
    mapping = json.loads((original / "research/mappings/competency-v0.3.json").read_text())
    for row in mapping["mappings"]:
        if row["research_code"] == "PYTHON":
            row["operational_code"] = "python_oop"
    target = tmp_path / "changed-mapping/research/mappings/competency-v0.3.json"
    target.parent.mkdir(parents=True)
    target.write_text(json.dumps(mapping))
    monkeypatch.setattr(importer, "ROOT", tmp_path / "changed-mapping")
    with pytest.raises(ContentError, match="import_operational_conflict"):
        repo.import_bank(ADMIN, manifest, items, apply=True)
    assert snapshot(db, manifest["package_name"]) == before


def test_caller_cannot_override_server_contract(contract_setup, tmp_path):
    db, repo = contract_setup
    _, manifest, items = setup_bundle(tmp_path)
    repo.import_bank(ADMIN, manifest, items, apply=True)
    stored = snapshot(db, manifest["package_name"])[0][0]["provenance"]["import_contract"]
    forged = {
        **manifest,
        "projection": {"technologies": ["typescript"]},
        "import_contract": deepcopy(stored),
    }
    with pytest.raises(ContentError, match="import_operational_conflict"):
        repo.import_bank(ADMIN, forged, items, apply=True)

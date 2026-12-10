import hashlib
import json

import pytest
from test_question_import import bundle, fixture_items

from app.questions import import_manifest as policy
from app.questions.importer import load_bundle


def modern(tmp_path, **changes):
    base, _ = fixture_items()
    path = bundle(tmp_path, "release-2030-alpha", [*base[:3], base[8]])
    values = json.loads(path.read_text())
    values.update(
        schema_version=1,
        source_format=policy.SOURCE_FORMAT,
        package_version=values.pop("version"),
        family_count=3,
    )
    values.update(changes)
    path.write_text(json.dumps(values))
    return path


def test_arbitrary_package_release_size_and_uneven_subset_of_skills(tmp_path):
    manifest, items, issues = load_bundle(modern(tmp_path))
    assert not issues and len(items) == 4
    assert [q.skill_id for q in items] == ["PYTHON"] * 3 + ["OOP"]
    assert manifest["package_version"] == "release-2030-alpha"
    assert "manifest_adapter" not in manifest


def test_explicit_legacy_adapter_reports_computed_family_count(tmp_path):
    base, _ = fixture_items()
    path = bundle(tmp_path, "legacy-custom-release", base[:1])
    original = json.loads(path.read_text())
    manifest, items, issues = load_bundle(path)
    assert len(items) == 1 and not issues
    assert manifest["manifest_adapter"]["original_manifest"] == original
    assert manifest["manifest_adapter"]["family_count_source"] == "computed_from_validated_payload"
    assert manifest["family_count"] == 1


@pytest.mark.parametrize(
    "change",
    [
        {"schema_version": 2},
        {"schema_version": True},
        {"source_format": "unknown_source"},
        {"item_count": 5},
        {"item_count": True},
        {"family_count": 4},
        {"family_count": None},
        {"package_version": ""},
        {"coverage": {"required_skills": ["SQL"]}},
        {"coverage": {"min_per_skill": 2}},
        {"coverage": {"max_per_skill": 2}},
    ],
)
def test_unsupported_schema_source_counts_and_bank_coverage_fail(tmp_path, change):
    with pytest.raises(ValueError):
        load_bundle(modern(tmp_path, **change))


def test_optional_coverage_policy_is_independent_of_schema(tmp_path):
    _, items, issues = load_bundle(
        modern(
            tmp_path,
            coverage={"required_skills": ["PYTHON", "OOP"], "min_per_skill": 1, "max_per_skill": 3},
        )
    )
    assert len(items) == 4 and not issues


def test_repackaging_superseded_content_cannot_bypass_rejection(tmp_path, monkeypatch):
    path = modern(tmp_path)
    raw = json.loads((path.parent / "bank.json").read_text())
    core = [{key: q[key] for key in policy.CORE_FIELDS} for q in raw]
    canonical = json.dumps(
        sorted(core, key=lambda q: q["question_id"]),
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    )
    monkeypatch.setattr(
        policy, "REJECTED_CORE_HASHES", {hashlib.sha256(canonical.encode()).hexdigest()}
    )
    raw.reverse()
    for q in raw:
        q["content_version"] = "99.99.99"
    payload = json.dumps(raw, indent=4).encode()
    (path.parent / "bank.json").write_bytes(payload)
    manifest = json.loads(path.read_text())
    manifest.update(
        package_name="renamed-source",
        package_version="new-release",
        sha256=hashlib.sha256(payload).hexdigest(),
    )
    path.write_text(json.dumps(manifest))
    with pytest.raises(ValueError, match="Superseded"):
        load_bundle(path)


def test_raw_rejected_hash_is_independent_of_package_identity(tmp_path, monkeypatch):
    path = modern(tmp_path)
    manifest = json.loads(path.read_text())
    monkeypatch.setattr(policy, "REJECTED_RAW_HASHES", {manifest["sha256"]})
    manifest.update(package_name="another-name", package_version="another-release")
    path.write_text(json.dumps(manifest))
    with pytest.raises(ValueError, match="Superseded"):
        load_bundle(path)


def test_explicit_operational_projection_does_not_rewrite_source_metadata(tmp_path):
    from app.questions.importer import body_for

    manifest, items, issues = load_bundle(
        modern(tmp_path, projection={"technologies": ["typescript"]})
    )
    assert not issues
    q = items[0]
    before = q.source_payload()
    body = body_for(q, {q.skill_id: "00000000-0000-4000-8000-000000000001"}, manifest["projection"])
    assert body.technologies == ["typescript"] and q.source_payload() == before

"""Versioned file format and optional bank coverage; release labels are not schemas."""

import hashlib
import json
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

SOURCE_FORMAT = "external_ai_candidate_json_v1"
REJECTED_RAW_HASHES = {"9e1c06bcf1a98bf148911606e798b067f840282b89052be8d890b962b20b29ec"}
REJECTED_CORE_HASHES = {"acb1aa3b4547a6dbad64e7222ef7010bacbd38480667575fb617264fb6f679ce"}
CORE_FIELDS = (
    "question_id",
    "question_family_id",
    "skill_id",
    "knowledge_objective",
    "stem_vi",
    "options",
    "correct_answer",
    "explanation_correct",
    "explanation_distractors",
    "misconception_tags",
    "source_name",
    "source_url",
    "expected_difficulty",
    "review_status",
    "irt_parameters",
    "data_class",
    "language",
)


class Coverage(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    required_skills: list[str] = Field(default_factory=list)
    min_per_skill: int | None = Field(default=None, ge=1)
    max_per_skill: int | None = Field(default=None, ge=1)

    @model_validator(mode="after")
    def valid(self):
        if len(set(self.required_skills)) != len(self.required_skills):
            raise ValueError("Duplicate coverage skill")
        if self.min_per_skill and self.max_per_skill and self.min_per_skill > self.max_per_skill:
            raise ValueError("Invalid coverage bounds")
        return self


class Projection(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    technologies: list[str] = Field(default_factory=lambda: ["python"], min_length=1, max_length=10)

    @model_validator(mode="after")
    def valid(self):
        import re

        if len(set(self.technologies)) != len(self.technologies) or any(
            not re.fullmatch(r"[a-z][a-z0-9_]*", code) for code in self.technologies
        ):
            raise ValueError("Projection requires distinct operational technology codes")
        return self


class Manifest(BaseModel):
    model_config = ConfigDict(extra="allow", strict=True)
    schema_version: int
    source_format: Literal["external_ai_candidate_json_v1"]
    package_name: str = Field(min_length=1, max_length=160, pattern=r"^[a-zA-Z0-9][a-zA-Z0-9._-]*$")
    package_version: str = Field(min_length=1, max_length=40, pattern=r"^\S+$")
    question_file: str = Field(min_length=1)
    sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    item_count: int = Field(gt=0)
    family_count: int | None = Field(default=None, gt=0)
    data_class: Literal["AI_AUTHORED_CANDIDATE"]
    data_scope: Literal["RESEARCH"] = "RESEARCH"
    coverage: Coverage | None = None
    projection: Projection = Field(default_factory=Projection)


def adapt_manifest(raw):
    if not isinstance(raw, dict):
        raise ValueError("Manifest must be an object")
    legacy = "schema_version" not in raw
    values = dict(raw)
    if legacy:
        if "version" not in raw or "package_version" in raw:
            raise ValueError(
                "Legacy manifests require version; modern manifests require schema_version"
            )
        values.update(schema_version=1, package_version=raw["version"])
        values.setdefault("source_format", SOURCE_FORMAT)
    if type(values.get("schema_version")) is not int or values["schema_version"] != 1:
        raise ValueError("Unsupported question-bank schema")
    parsed = Manifest.model_validate(values)
    if not legacy and parsed.family_count is None:
        raise ValueError("Modern manifests require family_count")
    if "version" in raw and raw["version"] != parsed.package_version:
        raise ValueError("Conflicting package release labels")
    result = {
        **values,
        "version": parsed.package_version,
        "projection": parsed.projection.model_dump(),
    }
    if legacy:
        result["manifest_adapter"] = {"kind": "legacy-v1", "original_manifest": raw}
    return result, parsed


def reject_superseded_source(checksum, values):
    if checksum in REJECTED_RAW_HASHES:
        raise ValueError("Superseded question bank source")
    # Ignore added metadata and order/whitespace: renaming/repackaging does not repair bad keys.
    if all(isinstance(q, dict) and set(CORE_FIELDS) <= q.keys() for q in values):
        core = [{k: q[k] for k in CORE_FIELDS} for q in values]
        core.sort(key=lambda q: str(q["question_id"]))
        canonical = json.dumps(core, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        if hashlib.sha256(canonical.encode()).hexdigest() in REJECTED_CORE_HASHES:
            raise ValueError("Superseded question bank content, regardless of package identity")


def validate_coverage(policy, questions):
    if policy is None:
        return
    counts = {}
    for q in questions:
        counts[q.skill_id] = counts.get(q.skill_id, 0) + 1
    if not set(policy.required_skills) <= counts.keys():
        raise ValueError("Bank-specific required skill coverage missing")
    for count in counts.values():
        if policy.min_per_skill is not None and count < policy.min_per_skill:
            raise ValueError("Bank-specific minimum coverage not met")
        if policy.max_per_skill is not None and count > policy.max_per_skill:
            raise ValueError("Bank-specific maximum coverage exceeded")


def operational_contract(manifest, skill_mapping):
    """Canonical materialized semantics, independent of legacy wrappers/descriptive labels.

    provenance/lineage are protected attribution, not free-form replay annotations.
    Coverage is an input validation gate and is rerun by load_bundle; it changes no rows.
    """
    normalized, parsed = adapt_manifest(manifest)
    return {
        "contract_version": 1,
        "projection_decoder": "external-ai-projection-v1",
        "schema_version": parsed.schema_version,
        "source_format": parsed.source_format,
        "projection": parsed.projection.model_dump(),
        "data_class": parsed.data_class,
        "data_scope": parsed.data_scope,
        "level": "FRESHER",
        "skill_mapping": dict(sorted(skill_mapping.items())),
        "provenance": normalized.get("provenance"),
        "lineage": normalized.get("lineage"),
    }

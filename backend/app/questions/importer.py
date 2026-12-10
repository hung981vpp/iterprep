"""Research question import: external authorship, atomic receipts, no approvals/IRT."""

import hashlib
import json
import re
from pathlib import Path
from typing import Literal
from uuid import NAMESPACE_URL, uuid5

from psycopg.types.json import Jsonb
from pydantic import ConfigDict, Field, ValidationError, model_validator

from app.content.authoring_repository import ContentError
from app.content.authoring_schemas import Input
from app.questions.import_manifest import (
    adapt_manifest,
    operational_contract,
    reject_superseded_source,
    validate_coverage,
)
from app.questions.repository import QuestionRepository, digest
from app.questions.schemas import QuestionBody, Reference

ROOT = Path(__file__).resolve().parents[3]


class Candidate(Input):
    # A receipt is a source snapshot: never strip supplied strings or invent missing fields.
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=False, strict=True)

    question_id: str = Field(pattern=r"^Q-[A-Z_]+-[0-9]{2,3}$")
    question_family_id: str = Field(pattern=r"^F-[A-Z_]+-[0-9]+$")
    skill_id: str = Field(pattern=r"^[A-Z_]+$")
    knowledge_objective: str = Field(min_length=1, max_length=4000)
    stem_vi: str = Field(min_length=1, max_length=20000)
    options: dict[str, str]
    correct_answer: str
    explanation_correct: str = Field(min_length=1, max_length=20000)
    explanation_distractors: dict[str, str]
    misconception_tags: dict[str, str]
    source_name: str = Field(min_length=1, max_length=300)
    source_url: str
    expected_difficulty: str = Field(min_length=1, max_length=120)
    review_status: Literal["UNREVIEWED"]
    irt_parameters: None
    data_class: Literal["AI_AUTHORED_CANDIDATE"]
    language: Literal["vi"]
    repo_skill_id: str | None = Field(default=None, min_length=1, max_length=64)
    level: Literal["FRESHER"] | None = None
    technology: str | None = Field(default=None, min_length=1, max_length=120)
    topic: str | None = Field(default=None, min_length=1, max_length=4000)
    code_snippet: str | None = Field(default=None, max_length=20000)
    difficulty_rationale: str | None = Field(default=None, max_length=20000)
    answer_verification_evidence: str | None = Field(default=None, max_length=20000)
    family_distinction: str | None = Field(default=None, max_length=20000)
    content_version: str | None = Field(default=None, pattern=r"^[0-9]+\.[0-9]+(?:\.[0-9]+)?$")
    revision_history: list[str] | None = Field(default=None, max_length=200)

    def source_payload(self):
        # Missing, explicit null and empty history remain distinct.
        return self.model_dump(mode="json", exclude_unset=True)

    @model_validator(mode="after")
    def consistency(self):
        ids = set(self.options)
        if ids != {"A", "B", "C", "D"} or self.correct_answer not in ids:
            raise ValueError("Four distinct choices with one valid key are required")
        if len(set(x.strip().casefold() for x in self.options.values())) != 4:
            raise ValueError("Duplicate option text")
        if set(self.explanation_distractors) != ids:
            raise ValueError("Each option needs an explanation")
        if set(self.misconception_tags) != ids - {self.correct_answer}:
            raise ValueError("Each distractor needs a draft label; key must not have one")
        Reference(
            reference_url=self.source_url,
            title=self.source_name,
            license_note="Original AI-authored candidate; reference for verification only",
        )
        return self


def load_bundle(manifest_path):
    path = Path(manifest_path).resolve()
    manifest, schema = adapt_manifest(json.loads(path.read_text(encoding="utf-8-sig")))
    artifact = (path.parent / schema.question_file).resolve()
    if path.parent not in artifact.parents or artifact.suffix.lower() != ".json":
        raise ValueError("Question file must be a JSON file inside the bundle directory")
    raw = artifact.read_bytes()
    checksum = hashlib.sha256(raw).hexdigest()
    if checksum != schema.sha256:
        raise ValueError("Question artifact hash mismatch")
    values = json.loads(raw.decode("utf-8-sig"))
    if not isinstance(values, list) or len(values) != schema.item_count:
        raise ValueError("Manifest item_count does not match artifact")
    reject_superseded_source(checksum, values)
    questions = []
    issues = []
    for index, value in enumerate(values):
        try:
            questions.append(Candidate.model_validate(value))
        except ValidationError as error:
            issues.extend(
                {"index": index, "location": list(e["loc"]), "type": e["type"]}
                for e in error.errors(include_input=False)
            )
    if issues:
        return manifest, [], issues
    ids = [q.question_id for q in questions]
    if len(set(ids)) != len(ids):
        raise ValueError("Duplicate external question ID")
    mapping = json.loads(
        (ROOT / "research/mappings/competency-v0.3.json").read_text(encoding="utf-8")
    )
    codes = {m["research_code"]: m["operational_code"] for m in mapping["mappings"]}
    families = {}
    for q in questions:
        if q.question_family_id in families and families[q.question_family_id] != q.skill_id:
            raise ValueError("A family cannot change skill")
        families[q.question_family_id] = q.skill_id
        body_for(q, {q.skill_id: "00000000-0000-4000-8000-000000000001"}, manifest["projection"])
        if q.skill_id not in codes:
            raise ValueError("Missing skill mapping")
        if q.repo_skill_id is not None and q.repo_skill_id != codes[q.skill_id]:
            raise ValueError("Supplied repository skill code conflicts with reviewed mapping")
    if schema.family_count is not None and len(families) != schema.family_count:
        raise ValueError("Manifest family_count does not match artifact")
    if schema.family_count is None:
        manifest["family_count"] = len(families)
        manifest["manifest_adapter"]["family_count_source"] = "computed_from_validated_payload"
    validate_coverage(schema.coverage, questions)
    return manifest, questions, []


def body_for(q, skills, projection=None):
    match = re.search(r"```(?:[A-Za-z0-9_]+)?\n(.*?)```", q.stem_vi, re.S)
    snippet = (
        q.code_snippet
        if "code_snippet" in q.model_fields_set
        else match.group(1).strip()
        if match
        else None
    )
    return QuestionBody(
        kind="CODE_SINGLE_CHOICE" if snippet else "SINGLE_CHOICE",
        code_snippet=snippet,
        skill_id=skills[q.skill_id],
        level="FRESHER",
        technologies=projection["technologies"] if projection else ["python"],
        stem=q.stem_vi,
        options=[{"id": k, "text": v} for k, v in q.options.items()],
        correct_option=q.correct_answer,
        explanation=q.explanation_correct,
        distractor_tags=q.misconception_tags,
        references=[
            {
                "reference_url": q.source_url,
                "title": q.source_name,
                "license_note": "Original AI-authored candidate; reference for verification only",
            }
        ],
        authoring_meta={
            "knowledge_objective": q.knowledge_objective,
            "explanation_distractors": q.explanation_distractors,
            "expected_difficulty": q.expected_difficulty,
            "research_skill_code": q.skill_id,
            "external_id": q.question_id,
        },
    )


class PreviewRollback(Exception):
    pass


class QuestionImportRepository(QuestionRepository):
    def import_bank(self, user, manifest, questions, *, apply=False):
        mapping = json.loads(
            (ROOT / "research/mappings/competency-v0.3.json").read_text(encoding="utf-8")
        )
        codes = {m["research_code"]: m["operational_code"] for m in mapping["mappings"]}
        contract = operational_contract(
            manifest, {q.skill_id: codes[q.skill_id] for q in questions}
        )
        # Authoritative server snapshot; never trust a caller-supplied import_contract.
        batch_provenance = {**manifest, "import_contract": contract}
        result = {
            "applied": apply,
            "inserted": 0,
            "reused": 0,
            "replayed": 0,
            "questions": [],
            "database_checked": True,
        }
        try:
            with self.transaction(user) as c:
                # Import may pre-lock an existing question; use the same writer lock order.
                c.execute("select pg_advisory_xact_lock(247,5)")
                name = manifest["package_name"]
                c.execute(
                    "select pg_advisory_xact_lock(hashtextextended(%s,0))",
                    ("question.import:" + name,),
                )
                row = c.execute(
                    """select * from app_private.question_import_batches
                    where package_name=%s and package_version=%s""",
                    (name, manifest["version"]),
                ).fetchone()
                if row and row["artifact_sha256"] != manifest["sha256"]:
                    raise ContentError("import_version_hash_conflict", 409)
                if row:
                    stored_manifest = row["provenance"]
                    stored_contract = stored_manifest.get("import_contract")
                    if stored_contract is None:
                        # Pre-contract batches retain their original manifest. Reconstruct only
                        # semantics defined by that legacy format, without rewriting history.
                        rows = c.execute(
                            """select distinct
                            coalesce(i.source_payload->>'skill_id',
                                     v.authoring_meta->>'research_skill_code') as research_code,
                            s.code as operational_code
                            from app_private.question_import_items i
                            join app_private.question_versions v on v.id=i.question_version_id
                            join app_private.skills s on s.id=v.skill_id where i.batch_id=%s""",
                            (row["id"],),
                        ).fetchall()
                        saved_mapping = {r["research_code"]: r["operational_code"] for r in rows}
                        if len(rows) != len(saved_mapping) or set(saved_mapping) != set(
                            contract["skill_mapping"]
                        ):
                            raise ContentError("import_operational_conflict", 409)
                        stored_contract = operational_contract(stored_manifest, saved_mapping)
                    if digest(stored_contract) != digest(contract):
                        raise ContentError("import_operational_conflict", 409)
                new_batch = row is None
                if row:
                    batch = row["id"]
                else:
                    batch = c.execute(
                        """insert into app_private.question_import_batches
                        (package_name,package_version,artifact_sha256,
                         data_class,provenance,created_by)
                        values(%s,%s,%s,'AI_AUTHORED_CANDIDATE',%s,%s) returning id""",
                        (
                            name,
                            manifest["version"],
                            manifest["sha256"],
                            Jsonb(batch_provenance),
                            user,
                        ),
                    ).fetchone()["id"]
                catalog = c.execute(
                    "select id,code from app_private.skills where is_active order by id for share"
                ).fetchall()
                existing = {r["code"]: r["id"] for r in catalog}
                if any(codes[q.skill_id] not in existing for q in questions):
                    raise ContentError("import_skill_mapping_missing", 422)
                skill_ids = {
                    code: existing[target] for code, target in codes.items() if target in existing
                }
                for q in questions:
                    item_hash = digest(q.source_payload())
                    receipt = c.execute(
                        """select item_sha256,question_version_id
                        from app_private.question_import_items
                        where batch_id=%s and external_id=%s""",
                        (batch, q.question_id),
                    ).fetchone()
                    if receipt:
                        if receipt["item_sha256"] != item_hash:
                            raise ContentError("import_item_hash_conflict", 409)
                        result["replayed"] += 1
                        continue
                    question_key = uuid5(
                        NAMESPACE_URL, "iterprep.question:" + name + ":" + q.question_id
                    )
                    family = uuid5(
                        NAMESPACE_URL, "iterprep.family:" + name + ":" + q.question_family_id
                    )
                    body = body_for(q, skill_ids, manifest.get("projection"))
                    old = c.execute(
                        """select id,content_hash,family_key,origin,data_scope
                        from app_private.question_versions where question_key=%s
                        order by version desc limit 1 for update""",
                        (question_key,),
                    ).fetchone()
                    if old and (
                        str(old["family_key"]) != str(family)
                        or old["origin"] != "AI"
                        or old["data_scope"] != "RESEARCH"
                    ):
                        raise ContentError("import_identity_conflict", 409)
                    if old and old["content_hash"] == digest(body.model_dump(mode="json")):
                        identifier = old["id"]
                        result["reused"] += 1
                    else:
                        identifier = self._insert(
                            c,
                            user,
                            body,
                            family=family,
                            question_key=question_key,
                            origin="AI",
                            batch_id=batch,
                            data_scope="RESEARCH",
                        ).id
                        result["inserted"] += 1
                    c.execute(
                        """insert into app_private.question_import_items
                        (batch_id,external_id,item_sha256,question_version_id,source_payload)
                        values(%s,%s,%s,%s,%s)""",
                        (batch, q.question_id, item_hash, identifier, Jsonb(q.source_payload())),
                    )
                    result["questions"].append(
                        {"external_id": q.question_id, "version_id": str(identifier)}
                    )
                if new_batch or result["inserted"] or result["reused"]:
                    self.audit(
                        c,
                        user,
                        "question.import",
                        "question_import_batches",
                        batch,
                        {
                            "artifact_sha256": manifest["sha256"],
                            "inserted": result["inserted"],
                            "reused": result["reused"],
                            "replayed": result["replayed"],
                        },
                    )
                if not apply:
                    raise PreviewRollback
        except PreviewRollback:
            pass
        return result

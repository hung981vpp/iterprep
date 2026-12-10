"""SYNTHETIC disposable AI/RAG fixture. No real API/model/bank data."""

from types import SimpleNamespace
from uuid import uuid4

from assessment_fixture import build_fixture
from psycopg.types.json import Jsonb

from app.agents.contracts import AIPolicy, JobRequest
from app.agents.provider import FakeProvider
from app.agents.service import AIService
from app.rag.service import RAGService, SourceInput
from app.rag.storage import MemoryStorage


def policy(**changes):
    return AIPolicy.model_validate(
        {
            "version": "ai-v1",
            "purpose": "TEST",
            "accepted": True,
            "evidence_ref": "SYNTHETIC TEST ONLY",
            "generation_model": "SYNTHETIC-fake",
            "embedding_id": "SYNTHETIC-embedding",
            "embedding_model": "SYNTHETIC-embedding",
            "dimensions": 3,
            "prompt_version": "iterprep-grounded-v1",
            "output_version": 1,
            "top_k": 3,
            "min_similarity": -1.0,
            "max_attempts": 2,
            "max_claims": 2,
            "timeout_seconds": 2.0,
            "deadline_seconds": 120,
            "lease_seconds": 120,
            "max_input_chars": 50000,
            "max_output_tokens": 500,
            "reservation_units": 1.0,
            "quota_window_seconds": 3600,
            "user_quota_units": 100.0,
            "global_quota_units": 1000.0,
            "user_max_jobs": 100,
            "global_max_jobs": 1000,
            **changes,
        }
    )


def setup_ai(db, factory, *, base=None, **policy_changes):
    e = base or build_fixture(db, factory, publication_fixture=True)
    if base is not None:
        from copy import deepcopy

        settings = deepcopy(e.settings)
        settings["assessment_service"]["purpose"] = "OPERATIONAL"
        settings["assessment_service"]["selection"] = "ROUND_ROBIN_UUID_V1"
        settings["assessment_service"].pop("adaptive_selection", None)
        v = db.execute("select max(version)+1 as v from app_private.assessment_configs").fetchone()[
            "v"
        ]
        cfg = db.execute(
            "insert into "
            "app_private.assessment_configs(version,algorithm_version,sca"
            "le_key,measurement_mode,settings,created_by) "
            "values(%s,%s,'synthetic-test-scale','CALIBRATED',%s,%s) "
            "returning id",
            (v, settings["assessment_service"]["engine_version"], Jsonb(settings), e.expert),
        ).fetchone()["id"]
        db.execute(
            "update app_private.assessment_configs set status='PUBLISHED' where id=%s", (cfg,)
        )
    s = e.service.start(e.user, e.goal, uuid4())
    while s.status == "ACTIVE":
        s = e.service.answer(e.user, s.id, s.current_item.item_id, "A", uuid4())
    assert s.result_available
    p = policy(**policy_changes)
    registry = db.execute(
        "select 1 from app_private.embedding_models where id=%s", (p.embedding_id,)
    ).fetchone()
    if not registry:
        db.execute(
            "insert into "
            "app_private.embedding_models(id,provider,model_name,dimensions) "
            "values(%s,'fake',%s,%s)",
            (p.embedding_id, p.embedding_model, p.dimensions),
        )
    db.execute("update app_private.operation_configs set status='RETIRED' where status='ACTIVE'")
    version = db.execute(
        "select coalesce(max(version),0)+1 as v from app_private.operation_configs"
    ).fetchone()["v"]
    settings = {
        "policy_version": "SYNTHETIC",
        "timeouts": {},
        "retention": {},
        "models": {},
        "budgets": {"per_user": 100.0, "global": 1000.0},
        "ai_agent": p.model_dump(mode="json"),
        "learning_service": {
            "version": "learning-v1",
            "purpose": "TEST",
            "accepted": True,
            "evidence_ref": "SYNTHETIC learning criteria only",
            "practice_min_answers": 1,
            "practice_min_accuracy": 1.0,
            "require_unassisted": False,
            "practice_seconds": 600,
            "hint_limit": 2,
            "family_policy": "UNSEEN_EVER",
        },
        "source_ingestion": {
            "version": "ingestion-v1",
            "purpose": "TEST",
            "accepted": True,
            "evidence_ref": "SYNTHETIC ingestion quota only",
            "max_bytes": 2000000,
            "max_chunks": 128,
            "window_seconds": 3600,
            "reservation_units": 1.0,
            "owner_window_units": 100.0,
            "global_window_units": 1000.0,
            "owner_concurrency": 3,
            "global_concurrency": 10,
            "max_attempts": 3,
            "lease_seconds": 120,
        },
    }
    cfg = db.execute(
        "insert into "
        "app_private.operation_configs(version,settings,created_by) "
        "values(%s,%s,%s) returning id",
        (version, Jsonb(settings), e.expert),
    ).fetchone()["id"]
    db.execute("update app_private.operation_configs set status='ACTIVE' where id=%s", (cfg,))
    storage = MemoryStorage()
    provider = FakeProvider()
    agents_db = factory(db, "tn_agents")
    rag_db = factory(db, "tn_rag")
    ai = AIService(agents_db, provider, allow_test=True)
    rag = RAGService(rag_db, provider, storage, allow_test=True)
    return SimpleNamespace(
        **vars(e),
        assessment=s.id,
        policy=p,
        ai=ai,
        rag=rag,
        provider=provider,
        storage=storage,
        agents_db=agents_db,
        rag_db=rag_db,
        operation_config=cfg,
    )


def source(
    e,
    *,
    activate=True,
    text="SYNTHETIC owned knowledge. Objects encapsulate behavior and data. " * 6,
):
    body = SourceInput(
        title="SYNTHETIC source",
        origin_uri="https://example.invalid/synthetic",
        license_note="CC0 SYNTHETIC test only",
        usage_evidence="Authored fixture",
        skill_ids=[str(k) for k in e.skills],
        framework_ids=[str(e.framework)],
        levels=["FRESHER"],
        technologies=["python"],
        content_type="text/markdown",
        text=text,
        chunking={"version": "SYNTHETIC-char-v1", "size_chars": 250, "overlap_chars": 30},
    )
    key = uuid4()
    result = e.rag.ingest(e.expert, body, key)
    if activate:
        e.rag.activate(e.expert, result["id"])
    e.ai_source_ids = getattr(e, "ai_source_ids", []) + [result["id"]]
    return result, body, key


def request(e, kind="GENERATE", **changes):
    return JobRequest(
        goal_id=str(e.goal),
        assessment_id=str(e.assessment),
        kind=kind,
        skill_id=str(e.skills[0]) if kind == "GENERATE" else None,
        objective="Explain encapsulation",
        practice_difficulty="STANDARD",
        **changes,
    )


def question(e, refs, stem=None):
    stem = stem or f"SYNTHETIC generated question for isolated fixture {e.goal}"
    return {
        "schema_version": 1,
        "skill_id": str(e.skills[0]),
        "level": "FRESHER",
        "technology": "python",
        "knowledge_objective": "Explain encapsulation",
        "stem": stem,
        "code_snippet": None,
        "options": [
            {"id": "A", "text": "SYNTHETIC valid choice"},
            {"id": "B", "text": "SYNTHETIC distractor"},
        ],
        "correct_option": "A",
        "explanation": "SYNTHETIC explanation from supplied knowledge",
        "distractor_explanations": {"B": "SYNTHETIC incorrect explanation"},
        "distractor_tags": {"B": "candidate-only"},
        "source_ids": [refs[0]["chunk_id"]],
        "difficulty_hint": "STANDARD",
    }


def chunks(e):
    return [
        {k: str(v) if k in ("chunk_id", "source_version_id") else v for k, v in r.items()}
        for r in e.db.execute(
            "select c.id as "
            "chunk_id,c.source_version_id,c.text_hash,c.locator,c.text_bo"
            "dy,s.checksum as source_checksum from "
            "app_private.source_chunks c join "
            "app_private.source_versions s on s.id=c.source_version_id "
            "where s.id=any(%s::uuid[]) order by c.ordinal,c.id",
            (getattr(e, "ai_source_ids", []),),
        ).fetchall()
    ]

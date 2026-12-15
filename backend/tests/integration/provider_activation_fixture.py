"""Legitimate TEST transitions only: no VERIFIED or successful live INSERT fixtures."""

import copy
import json
import time
from types import SimpleNamespace
from uuid import UUID, uuid4

from provider_configuration_fixture import allow_probe
from provider_runtime_fixture import worker
from psycopg.types.json import Jsonb

from app.agents.provider_configuration.contracts import ProviderDraft, VerificationRequest
from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest
from app.agents.provider_runtime.contracts import PROBE_UNIT
from app.rag.indexes.contracts import SpaceContract
from app.rag.indexes.operator import IndexOperator


def setup(f, database_factory, *, scope="TEST"):
    security = {
        **f.security,
        "id": str(uuid4()),
        "version": 2,
        "allowed_base_urls": [
            "https://api.xingchiapi.com/v1",
            "https://synthetic-provider.example/v1",
        ],
        "allowed_profiles": ["STANDARD_V1", "XINGCHI_RESPONSES_V1"],
    }
    f.command("REGISTER_SECURITY", f.signed(security))
    f.command("HEAD_SECURITY", {"id": security["id"]})
    space = "SYNTHETIC-space-" + uuid4().hex
    contract = SpaceContract(
        version="semantic-space-v1",
        upstream_route="SYNTHETIC-route",
        model_revision="SYNTHETIC-v1",
        tokenizer_revision="SYNTHETIC-v1",
        document_preprocessing="SYNTHETIC-identity",
        query_preprocessing="SYNTHETIC-identity",
        task_pairing="SYNTHETIC-document-query",
        dimensions=3,
        normalization="NONE",
        representation="VECTOR_FP32_LE_V1",
        distance="COSINE",
        evidence_ref="SYNTHETIC_ONLY",
    )
    operator = IndexOperator(f.operator.database, f.environment)
    operator.run(
        "REGISTER_SPACE",
        {
            "id": space,
            "provider": "synthetic-only",
            "model": "SYNTHETIC-embedding",
            "contract": contract.model_dump(),
        },
        f.epoch(),
        uuid4(),
    )

    # The index operator increments the shared epoch; refresh the fixture CAS counter.
    def command(command, payload):
        epoch = f.db.execute(
            "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
            (f.environment,),
        ).fetchone()["policy_epoch"]
        return f.operator.run(command, epoch, uuid4(), payload)

    f.command = command
    providers = {}
    for purpose in ("GENERATION", "EMBEDDING"):
        body = copy.deepcopy(f.body)
        body.update(
            data_scope=scope,
            provider_key=str(uuid4()),
            security_policy_ref={
                "id": security["id"],
                "version": 2,
                "sha256": f.signed(security)["sha256"],
                "environment": f.environment,
            },
        )
        if purpose == "EMBEDDING":
            body.update(
                purpose=purpose,
                base_url="https://synthetic-provider.example/v1",
                adapter="OPENAI_EMBEDDINGS_V1",
                profile="STANDARD_V1",
                model="SYNTHETIC-embedding",
                credential={"mode": "replace", "bearer": "SYNTHETIC_ONLY"},
                embedding_space_id=space,
                dimensions=3,
                dimensions_mode="EXPLICIT",
            )
        providers[purpose] = UUID(
            f.service.mutate(
                f.admin,
                "CREATE_PROVIDER",
                uuid4(),
                ProviderDraft.model_validate_json(json.dumps(body)),
            )["id"]
        )
    budgets = []
    permits = {}
    for purpose, pid in providers.items():
        b, permit = allow_probe(
            f,
            pid,
            version=len(budgets) + 1,
            budget_overrides={"unit_definition_id": PROBE_UNIT},
            permit_overrides={"unit_definition_id": PROBE_UNIT},
        )
        budgets.append(b)
        permits[purpose] = permit
    budget = {
        **budgets[-1],
        "id": str(uuid4()),
        "version": 3,
        "permits": [p for b in budgets for p in b["permits"]],
    }
    f.command("REGISTER_BUDGET", f.signed(budget))
    f.command("HEAD_BUDGET", {"id": budget["id"]})
    w, factory = worker(f, database_factory)
    checks = {}
    for purpose, pid in providers.items():
        checks[purpose] = {}
        for kind in (
            ("PLAN", "GENERATE")
            if purpose == "GENERATION"
            else ("EMBEDDING_SINGLE", "EMBEDDING_BATCH")
        ):
            job = f.service.mutate(
                f.admin,
                "QUEUE_TEST",
                uuid4(),
                ProbeRequest(
                    probe_kind=kind,
                    budget_policy_id=UUID(budget["id"]),
                    permit_id=permits[purpose],
                    reservation_units=1,
                    deadline_seconds=30,
                    reason="SYNTHETIC TEST",
                ),
                identity=pid,
            )
            outcome = w.work_once(f.admin)
            assert (
                outcome["status"] == "FAILED"
                and outcome["result_code"] == "synthetic_contract_only"
            )
            checks[purpose][kind] = job["id"]
    now = int(time.time())
    acceptances = []
    for purpose, pid in providers.items():
        row = f.db.execute(
            "select * from app_private.ai_provider_versions where id=%s", (pid,)
        ).fetchone()
        acceptances.append(
            {
                "id": str(uuid4()),
                "provider": {
                    "id": str(pid),
                    "version": 1,
                    "sha256": row["config_sha256"],
                    "environment": f.environment,
                },
                "credential_id": str(row["credential_id"]),
                "purpose": purpose,
                "data_scope": scope,
                "actor_scope": {"kind": "ADMIN_ALLOWLIST_V1", "actor_ids": [str(f.admin)]},
                "checks": checks[purpose],
                "valid_from": now - 1,
                "valid_until": now + 600,
                "authorization_ref": "SYNTHETIC_TEST_ONLY_" + purpose,
                "backend_access_approved": True,
                "data_use_approved": True,
                "capability_review_ref": "SYNTHETIC_CONTRACT_REVIEW_ONLY",
                **(
                    {"strict_schema_approved": True}
                    if purpose == "GENERATION"
                    else {"embedding_contract_approved": True}
                ),
            }
        )
    approval_security = {
        **security,
        "id": str(uuid4()),
        "version": 3,
        "provider_acceptances": acceptances,
    }
    f.command("REGISTER_SECURITY", f.signed(approval_security))
    f.command("HEAD_SECURITY", {"id": approval_security["id"]})
    return SimpleNamespace(
        f=f,
        db=f.db,
        providers=providers,
        checks=checks,
        security=approval_security,
        acceptances=acceptances,
        worker=w,
        factory=factory,
        space=space,
        operator=operator,
        database_factory=database_factory,
        budget=budget,
    )


def verify(e, purpose, key=None):
    request = VerificationRequest.model_validate_json(
        json.dumps(
            {
                "security_policy_ref": {
                    "id": e.security["id"],
                    "version": e.security["version"],
                    "sha256": e.f.signed(e.security)["sha256"],
                    "environment": e.f.environment,
                },
                "acceptance_id": next(a["id"] for a in e.acceptances if a["purpose"] == purpose),
                "reason": "SYNTHETIC TEST",
            }
        )
    )
    return e.f.service.mutate(
        e.f.admin, "VERIFY_PROVIDER", key or uuid4(), request, identity=e.providers[purpose]
    )


def draft(e, *, skills=(), subjects=None, framework_id=None):
    from ai_fixture import policy

    from app.agents.provider_runtime.resolver import ProviderResolver
    from app.rag.indexes.contracts import Acceptance, BuildRequest, BuildScope, DraftBinding
    from app.rag.indexes.service import IndexService
    from app.rag.indexes.worker import IndexWorker
    from app.rag.pipeline import checksum

    verified = {p: verify(e, p) for p in ("GENERATION", "EMBEDDING")}
    e.db.execute(
        "insert into app_private.technologies(code,name) values('python',"
        "'SYNTHETIC Python') on conflict(code) do nothing"
    )
    sid = uuid4()
    text = "SYNTHETIC owned source; not participant data."
    e.db.execute(
        (
            "insert into "
            "app_private.source_versions(id,version,title,origin_uri,license_"
            "note,checksum,created_by,processing_meta,technologies) "
            "values(%s,1,'SYNTHETIC "
            "source','https://example.invalid/synthetic','CC0 synthetic "
            "fixture',%s,%s,%s,array['python'])"
        ),
        (
            sid,
            checksum(text.encode()),
            e.f.admin,
            Jsonb(
                {
                    "scope": {
                        "framework_ids": [str(framework_id)] if framework_id else [],
                        "levels": ["FRESHER"],
                    }
                }
            ),
        ),
    )
    e.db.execute(
        (
            "insert into "
            "app_private.source_chunks(source_version_id,ordinal,text_body,lo"
            "cator,text_hash,embedding_model,embedding) "
            "values(%s,0,%s,'synthetic:0',%s,%s,'[0,1,0]')"
        ),
        (sid, text, checksum(text.encode()), e.space),
    )
    for skill in skills:
        e.db.execute(
            "insert into app_private.source_skills(source_version_id,skill_id) values(%s,%s)",
            (sid, skill),
        )
    e.db.execute(
        (
            "update app_private.source_versions set "
            "status='ACTIVE',activated_at=clock_timestamp() where id=%s"
        ),
        (sid,),
    )
    budget, permit = allow_probe(
        e.f,
        e.providers["EMBEDDING"],
        version=4,
        budget_overrides={
            "budget_class": "INGESTION",
            "unit_definition_id": "BOUNDED_EMBED_BATCH_V1",
        },
        permit_overrides={
            "unit_definition_id": "BOUNDED_EMBED_BATCH_V1",
            "actor_scope": {"kind": "SUBJECT_ALLOWLIST_V1", "actor_ids": [str(e.f.admin)]},
        },
    )
    service = IndexService(e.database_factory(e.db, "tn_operations"), e.f.environment)
    scope = BuildScope.model_validate_json(
        json.dumps(
            {
                "source_ids": [str(sid)],
                "provider_id": str(e.providers["EMBEDDING"]),
                "check_id": e.checks["EMBEDDING"]["EMBEDDING_BATCH"],
                "budget_id": budget["id"],
                "permit_id": str(permit),
                "deadline_seconds": 30,
                "mode": "EMBED_ALL",
                "index_key": str(uuid4()),
            }
        )
    )
    preview = service.preview(e.f.admin, scope)
    job = service.create(
        e.f.admin,
        BuildRequest.model_validate_json(
            json.dumps(
                scope.model_dump(mode="json") | {"expected_corpus_sha256": preview["corpus_sha256"]}
            )
        ),
        uuid4(),
    )
    resolver = ProviderResolver(e.f.keys, e.f.trust, factory=e.factory)
    w = IndexWorker(e.database_factory(e.db, "tn_provider_admin_worker"), resolver, e.f.environment)
    outcome = w.work_once(e.f.admin)
    assert outcome["status"] == "SUCCEEDED", outcome
    index = service.read(e.f.admin, "index", UUID(job["index_id"]))
    p = policy(
        generation_model="gpt-6-luna",
        embedding_id=e.space,
        embedding_model="SYNTHETIC-embedding",
        deadline_seconds=30,
        lease_seconds=30,
    )
    retrieval_hash = e.db.execute(
        (
            "select "
            "app_private.rag_sha(jsonb_build_object('top_k',3,'min_similarity"
            "',(%s::jsonb)->'min_similarity','space_sha256',%s::text)) as h"
        ),
        (Jsonb(p.model_dump(mode="json")), index["space_sha256"]),
    ).fetchone()["h"]
    service.validate(
        e.f.admin,
        UUID(job["index_id"]),
        Acceptance(
            quality_evidence_ref="SYNTHETIC_TEST_ONLY",
            retrieval_policy_sha256=retrieval_hash,
            expected_sha256=index["sha256"],
        ),
    )
    index = service.read(e.f.admin, "index", UUID(job["index_id"]))
    source = e.db.execute(
        (
            "insert into "
            "app_private.operation_configs(version,settings,created_by) "
            "select coalesce(max(version),0)+1,%s,%s from "
            "app_private.operation_configs returning id"
        ),
        (
            Jsonb(
                {
                    "policy_version": "SYNTHETIC_ONLY",
                    "timeouts": {},
                    "budgets": {"per_user": 100.0, "global": 1000.0},
                    "retention": {},
                    "models": {},
                    "ai_agent": p.model_dump(mode="json"),
                }
            ),
            e.f.admin,
        ),
    ).fetchone()["id"]
    exec_budgets = []
    exec_permits = {}
    for purpose, pid in e.providers.items():
        b, pm = allow_probe(
            e.f,
            pid,
            version=5 + len(exec_budgets),
            budget_overrides={
                "budget_class": "AI_EXECUTION",
                "unit_definition_id": "BOUNDED_MANAGED_CALL_V1",
            },
            permit_overrides={
                "unit_definition_id": "BOUNDED_MANAGED_CALL_V1",
                "actor_scope": {
                    "kind": "SUBJECT_ALLOWLIST_V1",
                    "actor_ids": sorted(str(s) for s in (subjects or [e.f.admin])),
                },
            },
        )
        exec_budgets.append(b)
        exec_permits[purpose] = pm
    execution = {
        **exec_budgets[-1],
        "id": str(uuid4()),
        "version": 7,
        "permits": [p for b in exec_budgets for p in b["permits"]],
    }
    e.f.command("REGISTER_BUDGET", e.f.signed(execution))
    e.f.command("HEAD_BUDGET", {"id": execution["id"]})
    binding = DraftBinding.model_validate_json(
        json.dumps(
            {
                "source_config_id": str(source),
                "generation_provider_id": str(e.providers["GENERATION"]),
                "generation_check_id": e.checks["GENERATION"]["PLAN"],
                "generation_permit_id": str(exec_permits["GENERATION"]),
                "embedding_provider_id": str(e.providers["EMBEDDING"]),
                "embedding_check_id": e.checks["EMBEDDING"]["EMBEDDING_BATCH"],
                "embedding_permit_id": str(exec_permits["EMBEDDING"]),
                "execution_budget_id": execution["id"],
                "generation_verification": verified["GENERATION"]["verification_ref"],
                "embedding_verification": verified["EMBEDDING"]["verification_ref"],
                "index": {
                    "id": job["index_id"],
                    "version": index["version"],
                    "sha256": index["sha256"],
                    "environment": e.f.environment,
                    "corpus_sha256": index["corpus_sha256"],
                    "space_id": e.space,
                    "space_sha256": index["space_sha256"],
                },
            }
        )
    )
    result = service.draft(e.f.admin, binding)
    return SimpleNamespace(
        id=UUID(result["id"]),
        binding=binding,
        policy=p,
        index=index,
        resolver=resolver,
        execution=execution,
        source_id=sid,
    )


def activate(e, cfg, key=None, preview=None):
    from app.agents.provider_configuration.contracts import ImpactMutation

    preview = preview or e.f.service.impact(e.f.admin, "ACTIVATE", cfg.id)
    return e.f.service.mutate(
        e.f.admin,
        "ACTIVATE_CONFIG",
        key or uuid4(),
        ImpactMutation(
            confirmation_token=preview["confirmation_token"],
            acknowledged_maximum=preview["counts"]["total"],
            reason="SYNTHETIC TEST",
        ),
        identity=cfg.id,
        if_match=preview["etag"],
    )

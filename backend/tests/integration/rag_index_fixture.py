"""Disposable SYNTHETIC bootstrap only; never provider validation/production data."""

import copy
import json
from types import SimpleNamespace
from uuid import uuid4

from provider_configuration_fixture import allow_probe
from provider_runtime_fixture import SyntheticFactory
from psycopg.types.json import Jsonb
from pydantic import SecretStr

from app.agents.provider_configuration.crypto import canonical, sha
from app.agents.provider_runtime.probes import schema_hash
from app.agents.provider_runtime.resolver import ProviderResolver
from app.rag.indexes.contracts import BuildRequest, BuildScope, SpaceContract
from app.rag.indexes.operator import IndexOperator
from app.rag.indexes.service import IndexService
from app.rag.indexes.worker import IndexWorker
from app.rag.pipeline import checksum


def fixture(f, database_factory):
    assert f.environment.startswith("test_")

    # Real operator capability remains mandatory; the fixture reads the current CAS epoch.
    def command(command, payload):
        epoch = f.db.execute(
            "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
            (f.environment,),
        ).fetchone()["policy_epoch"]
        return f.operator.run(command, epoch, uuid4(), payload)

    f.command = command
    security = {
        **f.security,
        "id": str(uuid4()),
        "version": 2,
        "allowed_base_urls": ["https://synthetic-provider.example/v1"],
        "allowed_profiles": ["STANDARD_V1"],
    }
    signed = f.signed(security)
    command("REGISTER_SECURITY", signed)
    command("HEAD_SECURITY", {"id": security["id"]})
    operator = IndexOperator(f.operator.database, f.environment)
    space = "SYNTHETIC-space-" + uuid4().hex
    contract = SpaceContract(
        version="semantic-space-v1",
        upstream_route="SYNTHETIC-route",
        model_revision="SYNTHETIC-v1",
        tokenizer_revision="SYNTHETIC-v1",
        document_preprocessing="SYNTHETIC-identity-v1",
        query_preprocessing="SYNTHETIC-identity-v1",
        task_pairing="SYNTHETIC-document-query",
        dimensions=3,
        normalization="NONE",
        representation="VECTOR_FP32_LE_V1",
        distance="COSINE",
        evidence_ref="SYNTHETIC_ONLY",
    )
    epoch = f.db.execute(
        "select policy_epoch from app_private.ai_operator_policy_heads where environment=%s",
        (f.environment,),
    ).fetchone()["policy_epoch"]
    operator.run(
        "REGISTER_SPACE",
        {
            "id": space,
            "provider": "synthetic-only",
            "model": "SYNTHETIC-embedding",
            "contract": contract.model_dump(),
        },
        epoch,
        uuid4(),
    )
    pid, cid, key = uuid4(), uuid4(), uuid4()
    body = {
        **copy.deepcopy(f.body),
        "provider_key": str(key),
        "purpose": "EMBEDDING",
        "base_url": "https://synthetic-provider.example/v1",
        "adapter": "OPENAI_EMBEDDINGS_V1",
        "profile": "STANDARD_V1",
        "model": "SYNTHETIC-embedding",
        "embedding_space_id": space,
        "dimensions": 3,
        "dimensions_mode": "EXPLICIT",
        "credential": {"mode": "replace", "bearer": "SYNTHETIC_ONLY"},
        "security_policy_ref": {
            "id": security["id"],
            "version": 2,
            "sha256": signed["sha256"],
            "environment": f.environment,
        },
    }
    # Historical VERIFIED/USABLE fixture INSERTS require disposable root, unavailable
    # through the application. Actual A4 fake execution is tagged SYNTHETIC_CONTRACT.
    cfg = {k: v for k, v in body.items() if k not in ("credential", "reason")}
    cfg.update(id=str(pid), credential_id=str(cid), version=1)
    binding = dict(
        credential_id=str(cid),
        provider_key=str(key),
        purpose="EMBEDDING",
        base_url=cfg["base_url"],
        environment=f.environment,
        format=1,
    )
    envelope = f.keys.encrypt(binding, SecretStr("SYNTHETIC_ONLY"), None)
    f.db.execute(
        """insert into app_private.ai_provider_credentials(id,provider_key,purpose,base_url,
        environment,binding,ciphertext,nonce,wrapped_dek,wrap_nonce,kek_version,algorithm,state,created_by)
        values(%s,%s,'EMBEDDING',%s,%s,%s,%s,%s,%s,%s,%s,%s,'USABLE',%s)""",
        (
            cid,
            key,
            cfg["base_url"],
            f.environment,
            Jsonb(binding),
            envelope["ciphertext"],
            envelope["nonce"],
            envelope["wrapped_dek"],
            envelope["wrap_nonce"],
            envelope["kek_version"],
            envelope["algorithm"],
            f.admin,
        ),
    )
    cfg["environment"] = f.environment
    f.db.execute(
        """insert into app_private.ai_provider_versions(id,provider_key,version,environment,
        purpose,credential_id,security_id,embedding_space_id,config,canonical_config,config_sha256,state,created_by)
        values(%s,%s,1,%s,'EMBEDDING',%s,%s,%s,%s,%s,%s,'VERIFIED',%s)""",
        (
            pid,
            key,
            f.environment,
            cid,
            security["id"],
            space,
            Jsonb(cfg),
            canonical(cfg).decode(),
            sha(cfg),
            f.admin,
        ),
    )
    budget, permit = allow_probe(
        f,
        pid,
        budget_overrides={
            "unit_definition_id": "BOUNDED_EMBED_BATCH_V1",
            "budget_class": "INGESTION",
        },
        permit_overrides={
            "unit_definition_id": "BOUNDED_EMBED_BATCH_V1",
            "actor_scope": {"kind": "SUBJECT_ALLOWLIST_V1", "actor_ids": [str(f.admin)]},
        },
    )
    qid = uuid4()
    f.db.execute(
        """insert into app_private.ai_admin_jobs(id,kind,actor_id,environment,
        provider_id,credential_id,
        security_id,guard_security_id,budget_id,guard_budget_id,evidence_class,pins,request_hash,permit_id,
        reserved_units,unit_definition_id,status,deadline_at,finished_at,provider_calls,result_code,probe_kind,
        probe_schema_sha256,result_report) values(%s,'PROVIDER_TEST',%s,%s,%s,%s,%s,%s,%s,%s,
        'LIVE_COMPATIBILITY',%s,%s,%s,
        1,'SYNTHETIC-bootstrap', 'SUCCEEDED',clock_timestamp()+interval '30 seconds',
        clock_timestamp(),1,'probe_succeeded','EMBEDDING_BATCH',%s,%s)""",
        (
            qid,
            f.admin,
            f.environment,
            pid,
            cid,
            security["id"],
            security["id"],
            budget["id"],
            budget["id"],
            Jsonb({"provider_hash": sha(cfg)}),
            "0" * 64,
            permit,
            schema_hash("EMBEDDING_BATCH", "EMBEDDING", registry_id=space, dimensions=3),
            Jsonb({"outcome": "probe_succeeded", "evidence_class": "LIVE_COMPATIBILITY"}),
        ),
    )
    legacy = "SYNTHETIC-legacy-" + uuid4().hex
    f.db.execute(
        "insert into app_private.embedding_models(id,provider,model_name,dimensions) "
        "values(%s,'fake','SYNTHETIC-legacy',3)",
        (legacy,),
    )
    sid = uuid4()
    text = "SYNTHETIC private source only"
    f.db.execute(
        """insert into app_private.source_versions(id,version,title,origin_uri,license_note,
        checksum,created_by,processing_meta)
        values(%s,1,'SYNTHETIC source','https://example.invalid/synthetic',
        'CC0 synthetic fixture',%s,%s,%s)""",
        (
            sid,
            checksum(text.encode()),
            f.admin,
            Jsonb({"scope": {"framework_ids": [], "levels": []}}),
        ),
    )
    for n in range(3):
        text = f"SYNTHETIC chunk {n}"
        f.db.execute(
            """insert into app_private.source_chunks(source_version_id,ordinal,text_body,locator,
            text_hash,embedding_model,embedding)
            values(%s,%s,%s,%s,%s,%s,'[0,1,0]')""",
            (sid, n, text, f"synthetic:{n}", checksum(text.encode()), legacy),
        )
    f.db.execute(
        "update app_private.source_versions set status='ACTIVE',"
        "activated_at=clock_timestamp() where id=%s",
        (sid,),
    )
    service = IndexService(database_factory(f.db, "tn_operations"), f.environment)
    scope = BuildScope.model_validate_json(
        json.dumps(
            dict(
                source_ids=[str(sid)],
                provider_id=str(pid),
                check_id=str(qid),
                budget_id=budget["id"],
                permit_id=str(permit),
                deadline_seconds=30,
                mode="EMBED_ALL",
                index_key=str(uuid4()),
            )
        )
    )
    factory = SyntheticFactory()
    resolver = ProviderResolver(f.keys, f.trust, factory=factory)
    worker = IndexWorker(
        database_factory(f.db, "tn_provider_admin_worker"), resolver, f.environment
    )
    return SimpleNamespace(
        f=f,
        db=f.db,
        service=service,
        scope=scope,
        worker=worker,
        factory=factory,
        pid=pid,
        qid=qid,
        budget=budget,
        permit=permit,
        space=space,
        operator=operator,
        sid=sid,
        resolver=resolver,
    )


def create(e):
    preview = e.service.preview(e.f.admin, e.scope)
    body = BuildRequest.model_validate_json(
        json.dumps(
            e.scope.model_dump(mode="json") | {"expected_corpus_sha256": preview["corpus_sha256"]}
        )
    )
    return e.service.create(e.f.admin, body, uuid4()), body

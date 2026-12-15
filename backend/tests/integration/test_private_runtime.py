"""Exact signed synthetic private policies; no tailnet or provider requests."""

import copy
import json
from uuid import UUID, uuid4

import pytest
from pg_support import Database
from provider_configuration_fixture import CANARY, allow_probe
from provider_review_fixture import request
from provider_runtime_fixture import SyntheticFactory, worker
from test_provider_configuration import bridge as bridge
from test_provider_configuration import f as f

from app.agents.provider_configuration.contracts import ProviderDraft
from app.agents.provider_runtime.contracts import PROBE_UNIT

URL = "https://synthetic-node.synthetic-tailnet.ts.net/v1"
PEERS = ["100.64.0.7", "fd7a:115c:a1e0::7"]


def security(f, version=2, change=None):
    doc = copy.deepcopy(f.security)
    doc.update(
        id=str(uuid4()),
        version=version,
        allowed_base_urls=[URL],
        allowed_profiles=["STANDARD_V1"],
        private_endpoints=[{"base_url": URL, "purpose": "EMBEDDING", "peer_addresses": PEERS}],
    )
    if change in ("missing", "withdrawn"):
        doc["private_endpoints"] = []
    elif change == "mismatched":
        doc["private_endpoints"][0]["peer_addresses"] = ["100.64.0.8"]
    elif change == "destination":
        doc["private_endpoints"][0]["base_url"] = URL.replace("/v1", "/v2")
        doc["allowed_base_urls"].append(URL.replace("/v1", "/v2"))
    elif change == "deny-v4":
        doc["denied_networks"] = ["100.64.0.7/32"]
    elif change == "deny-v6":
        doc["denied_networks"] = ["fd7a:115c:a1e0::7/128"]
    f.command("REGISTER_SECURITY", f.signed(doc))
    f.command("HEAD_SECURITY", {"id": doc["id"]})
    return doc


def queue(f, *, original_change=None):
    doc = security(f, change=original_change)
    space = "SYNTHETIC-private-" + uuid4().hex
    f.db.execute(
        "insert into app_private.embedding_models(id,provider,model_name,dimensions) "
        "values(%s,'synthetic','SYNTHETIC-embedding',3)",
        (space,),
    )
    body = copy.deepcopy(f.body)
    body.update(
        purpose="EMBEDDING",
        base_url=URL,
        adapter="OPENAI_EMBEDDINGS_V1",
        profile="STANDARD_V1",
        model="SYNTHETIC-embedding",
        dimensions=3,
        dimensions_mode="EXPLICIT",
        embedding_space_id=space,
        credential={"mode": "replace", "bearer": CANARY},
        security_policy_ref={
            "id": doc["id"],
            "version": 2,
            "sha256": f.signed(doc)["sha256"],
            "environment": f.environment,
        },
    )
    pid = UUID(
        f.service.mutate(
            f.admin, "CREATE_PROVIDER", uuid4(), ProviderDraft.model_validate_json(json.dumps(body))
        )["id"]
    )
    budget, permit = allow_probe(
        f,
        pid,
        budget_overrides={"unit_definition_id": PROBE_UNIT},
        permit_overrides={"unit_definition_id": PROBE_UNIT},
    )
    probe = request(budget, permit).model_copy(update={"probe_kind": "EMBEDDING_SINGLE"})
    return f.service.mutate(f.admin, "QUEUE_TEST", uuid4(), probe, identity=pid)["id"]


@pytest.mark.parametrize(
    "change", ["missing", "withdrawn", "mismatched", "destination", "deny-v4", "deny-v6"]
)
def test_private_preflight_rejects_before_decryption_and_call(f, monkeypatch, change):
    job = queue(f, original_change="missing" if change == "missing" else None)
    if change != "missing":
        security(f, version=3, change=change)
    decryptions = []
    monkeypatch.setattr(
        f.keys,
        "decrypt",
        lambda *a: decryptions.append(True) or pytest.fail("Decrypt before private permission"),
    )
    w, factory = worker(f, lambda db, role: Database(db, role))
    outcome = w.work_once(f.admin)
    assert outcome["status"] == "FAILED" and outcome["result_code"] == "provider_failed"
    assert decryptions == [] and factory.calls == []
    saved = f.db.execute(
        "select provider_calls from app_private.ai_admin_jobs where id=%s", (job,)
    ).fetchone()
    assert saved["provider_calls"] == 0
    assert (
        f.db.execute(
            "select count(*) as n from app_private.ai_runtime_calls where admin_job_id=%s", (job,)
        ).fetchone()["n"]
        == 0
    )


@pytest.mark.parametrize("change", ["withdrawn", "mismatched", "destination", "deny-v4", "deny-v6"])
def test_private_policy_change_during_fake_call_blocks_inspect_and_result(f, monkeypatch, change):
    job = queue(f)
    before = f.db.execute(
        "select pins from app_private.ai_admin_jobs where id=%s", (job,)
    ).fetchone()["pins"]
    factory = SyntheticFactory(hook=lambda: security(f, version=3, change=change))
    real_decrypt = f.keys.decrypt
    decryptions = []

    def decrypt(*args):
        decryptions.append(True)
        return real_decrypt(*args)

    monkeypatch.setattr(f.keys, "decrypt", decrypt)
    w, _ = worker(f, lambda db, role: Database(db, role), factory=factory)
    outcome = w.work_once(f.admin)
    assert outcome["status"] == "FAILED" and outcome["result_code"] == "provider_failed"
    assert len(factory.calls) == 1 and len(decryptions) == 1
    saved = f.db.execute(
        "select pins,provider_calls,result_report,usage_known "
        "from app_private.ai_admin_jobs where id=%s",
        (job,),
    ).fetchone()
    assert saved["pins"] == before and saved["provider_calls"] == 1 and saved["usage_known"]
    assert saved["result_report"]["outcome"] == "provider_failed"
    assert saved["result_report"]["evidence_class"] == "SYNTHETIC_CONTRACT"
    assert w.work_once(f.admin) is None

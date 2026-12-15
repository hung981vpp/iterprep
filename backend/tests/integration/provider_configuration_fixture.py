"""Isolated synthetic operator trust, credentials and policies. Never live evidence."""

import json
import os
import time
from contextlib import contextmanager
from types import SimpleNamespace
from uuid import uuid4

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from psycopg.types.json import Jsonb

from app.agents.provider_configuration.contracts import ProviderDraft
from app.agents.provider_configuration.crypto import Keyrings, canonical, encode, sha
from app.agents.provider_configuration.operator import PolicyOperator
from app.agents.provider_configuration.policies import PolicyTrust
from app.agents.provider_configuration.service import ConfigurationService

LIMITS = dict(
    connect_seconds=1.0,
    read_seconds=1.0,
    write_seconds=1.0,
    pool_seconds=1.0,
    dns_seconds=1.0,
    max_request_bytes=10000,
    max_response_bytes=20000,
    max_header_bytes=1000,
    max_json_depth=10,
    max_json_items=1000,
    max_concurrency=1,
    max_dns_addresses=4,
    max_embedding_batch=4,
)
CANARY = "SYNTHETIC_CREDENTIAL_NEVER_LOG_247"


def key_files(path):
    path.mkdir(exist_ok=True, parents=True)
    for kind in ("kek", "integrity"):
        file = path / f"{kind}.json"
        file.write_text(json.dumps({"current": "one", "keys": {"one": encode(os.urandom(32))}}))
        file.chmod(0o600)
    return Keyrings(str(path))


class OperatorBridge:
    def __init__(self, db):
        self.db = db

    @contextmanager
    def transaction(self, user):
        self.db.execute("set session authorization tn_ai_policy_operator_api")
        self.db.execute("begin")
        try:
            self.db.execute("set local role tn_ai_policy_operator")
            yield self.db
            self.db.execute("commit")
        except Exception:
            self.db.execute("rollback")
            raise
        finally:
            self.db.execute("set session authorization postgres")


def fixture(db, path, database_factory, operator_database=None):
    env = "test_" + uuid4().hex[:12]
    admin = uuid4()
    db.execute(
        "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
        (admin, Jsonb({"name": "SYNTHETIC ONLY"})),
    )
    db.execute("insert into app_private.user_roles(user_id,role_code) values(%s,'admin')", (admin,))
    keys = key_files(path)
    signing = Ed25519PrivateKey.generate()
    (path / "trust.json").write_text(
        json.dumps(
            {
                "test-signing": {
                    "state": "TRUSTED",
                    "public_key": encode(signing.public_key().public_bytes_raw()),
                    "environments": [env],
                    "kinds": ["SECURITY", "BUDGET"],
                }
            }
        )
    )
    trust = PolicyTrust(str(path), env)
    operator = PolicyOperator(operator_database or OperatorBridge(db), env, trust, keys)
    s = ConfigurationService(database_factory(db, role="tn_operations"), env, keys, trust)

    def signed(document):
        raw = canonical(document)
        return dict(
            document=raw.decode(),
            sha256=sha(document),
            signing_key_id="test-signing",
            signature=encode(signing.sign(b"ITERPREP_POLICY_V1\0" + raw)),
        )

    epoch = 0

    def command(action, payload):
        nonlocal epoch
        result = operator.run(action, epoch, uuid4(), payload)
        epoch = result["policy_epoch"]
        return result

    now = int(time.time())
    security = dict(
        schema_version=1,
        id=str(uuid4()),
        policy_key=str(uuid4()),
        version=1,
        environment=env,
        valid_from=now - 10,
        valid_until=now + 3600,
        provenance="SYNTHETIC_TEST_ONLY",
        kind="SECURITY",
        allowed_base_urls=["https://api.xingchiapi.com/v1"],
        allowed_profiles=["XINGCHI_RESPONSES_V1"],
        limits=LIMITS,
        denied_networks=[],
    )
    sec = signed(security)
    command("REGISTER_SECURITY", sec)
    command("HEAD_SECURITY", {"id": security["id"]})
    body = dict(
        provider_key=str(uuid4()),
        purpose="GENERATION",
        base_url="https://api.xingchiapi.com/v1",
        adapter="OPENAI_RESPONSES_V1",
        profile="XINGCHI_RESPONSES_V1",
        bearer_mode="REQUIRED",
        model="gpt-6-luna",
        credential={"mode": "replace", "bearer": CANARY, "vendor": "SYNTHETIC_VENDOR_247"},
        security_policy_ref=dict(
            id=security["id"], version=1, sha256=sec["sha256"], environment=env
        ),
        limits=LIMITS,
        reason="Synthetic isolated fixture",
    )
    draft = ProviderDraft.model_validate_json(json.dumps(body))
    return SimpleNamespace(
        db=db,
        path=path,
        environment=env,
        admin=admin,
        keys=keys,
        trust=trust,
        signing=signing,
        operator=operator,
        service=s,
        command=command,
        signed=signed,
        security=security,
        body=body,
        draft=draft,
        epoch=lambda: epoch,
    )


def allow_probe(
    f,
    provider,
    *,
    units=100,
    concurrent=2,
    version=1,
    policy_key=None,
    max_calls=100,
    permit_id=None,
    authorization_ref=None,
    permit_overrides=None,
    budget_overrides=None,
):
    now = int(time.time())
    permit = permit_id or uuid4()
    candidate = f.db.execute(
        "select * from app_private.ai_provider_versions where id=%s", (provider,)
    ).fetchone()
    budget = dict(
        schema_version=2,
        id=str(uuid4()),
        policy_key=policy_key or str(uuid4()),
        version=version,
        environment=f.environment,
        valid_from=now - 10,
        valid_until=now + 3600,
        provenance="SYNTHETIC_TEST_ONLY",
        kind="BUDGET",
        budget_class="PROVIDER_TEST",
        accounting_scope="ENVIRONMENT_CLASS_V1",
        unit_definition_id="synthetic-test-unit",
        window_seconds=60,
        global_units=units,
        subject_units=units,
        global_concurrent=concurrent,
        subject_concurrent=concurrent,
        max_reservation_units=units,
        max_calls=1,
        deadline_seconds=30,
        permits=[
            dict(
                id=str(permit),
                provider_id=str(provider),
                candidate_sha256=candidate["config_sha256"],
                environment=f.environment,
                model=candidate["config"]["model"],
                purpose=candidate["purpose"],
                actor_scope={"kind": "ADMIN_ALLOWLIST_V1", "actor_ids": [str(f.admin)]},
                evidence_class="LIVE_COMPATIBILITY",
                valid_from=now - 10,
                max_calls=max_calls,
                unit_definition_id="synthetic-test-unit",
                expires_at=now + 1000,
                max_units=units,
                authorization_ref=authorization_ref or "SYNTHETIC_" + str(permit),
                backend_access_approved=True,
                data_use_approved=True,
            )
        ],
    )
    budget["permits"][0].update(permit_overrides or {})
    budget.update(budget_overrides or {})
    f.command("REGISTER_BUDGET", f.signed(budget))
    f.command("HEAD_BUDGET", {"id": budget["id"]})
    return budget, permit

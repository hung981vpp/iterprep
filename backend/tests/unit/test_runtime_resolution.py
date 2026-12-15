"""A3 pure contracts, no defaults/fallback and no ambient-key activation."""

import json
from threading import Event
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.agents.provider import ProviderError
from app.agents.provider_configuration.crypto import Keyrings
from app.agents.provider_configuration.policies import PolicyTrust
from app.agents.provider_runtime.contracts import ExecutionPins
from app.agents.provider_runtime.resolver import ProviderResolver
from app.agents.provider_runtime.worker import ProviderScheduler, ProviderTestWorker
from app.core.settings import Settings


def pins():
    ref = {"id": str(uuid4()), "version": 1, "sha256": "a" * 64, "environment": "synthetic"}
    binding = {
        "provider": ref,
        "security": ref,
        "credential_id": str(uuid4()),
        "check_id": str(uuid4()),
        "schema_sha256": "b" * 64,
    }
    return {
        "version": "provider-execution-v1",
        "operation": ref,
        "generation": binding,
        "embedding": binding,
        "embedding_space": ref,
        "budget": ref,
        "prompt_version": "SYNTHETIC_V1",
        "output_version": 1,
        "context_sha256": "c" * 64,
    }


def test_execution_pin_roundtrip_and_immutable_references():
    value = ExecutionPins.model_validate_json(json.dumps(pins()))
    assert ExecutionPins.model_validate_json(value.model_dump_json()) == value
    with pytest.raises(ValidationError):
        value.generation.provider.version = 2
    with pytest.raises(ValidationError):
        value.prompt_version = "hot-swap"


@pytest.mark.parametrize("change", ["environment", "schema", "extra", "missing"])
def test_execution_pins_reject_incompatible_or_partial_snapshots(change):
    raw = pins()
    if change == "environment":
        raw["budget"] = raw["budget"] | {"environment": "other"}
    elif change == "schema":
        raw["generation"] = raw["generation"] | {"schema_sha256": "invalid"}
    elif change == "extra":
        raw["api_key"] = "SYNTHETIC_MUST_REJECT"
    else:
        del raw["embedding"]
    with pytest.raises(ValidationError):
        ExecutionPins.model_validate_json(json.dumps(raw))


def test_resolver_preserves_legacy_and_never_defaults_v2_to_environment():
    legacy = object()
    resolver = ProviderResolver(Keyrings(""), PolicyTrust("", "synthetic"), legacy=legacy)
    assert resolver.for_job({"model_config": {"policy": {"version": "ai-v1"}}}) is legacy
    with pytest.raises(ProviderError, match="provider_resolution_unavailable"):
        resolver.for_job({"model_config": {"policy": {"version": "ai-v2"}}})
    with pytest.raises(ProviderError, match="ai_v2_index_unavailable"):
        resolver.for_job({"provider_execution_pins": pins()})


@pytest.mark.parametrize(
    "field,value",
    [
        ("batch_size", 0),
        ("batch_size", True),
        ("concurrency", 17),
        ("concurrency", False),
        ("poll_seconds", 0),
        ("poll_seconds", float("nan")),
    ],
)
def test_scheduler_bounds(field, value):
    with pytest.raises(ValueError):
        ProviderScheduler(None, **{field: value})


def test_idle_scheduler_waits_and_gracefully_stops():
    class Worker:
        def maintain(self, batch):
            return 0

        def owners(self, batch):
            return []

    class Stop:
        def __init__(self):
            self.waits = []

        def is_set(self):
            return bool(self.waits)

        def wait(self, seconds):
            self.waits.append(seconds)

    stop = Stop()
    ProviderScheduler(Worker(), poll_seconds=0.5).run(stop)
    assert stop.waits == [0.5]
    assert ProviderScheduler(Worker()).tick(Event())["outcomes"] == []


@pytest.mark.parametrize(
    "url",
    [
        "postgresql://tn_operations_api@db.example/postgres?sslmode=verify-full",
        "postgresql://tn_provider_admin_worker_api@db.example/postgres?sslmode=require",
        "postgresql://postgres@db.example/postgres?sslmode=verify-full",
    ],
)
def test_worker_setting_requires_its_own_login_and_verified_tls(url):
    with pytest.raises(ValidationError):
        Settings(_env_file=None, provider_worker_database_url=url)


def test_worker_setting_accepts_separate_role_without_legacy_openai_key():
    value = Settings(
        _env_file=None,
        provider_worker_database_url="postgresql://tn_provider_admin_worker_api@db.example/postgres?sslmode=verify-full",
    )
    assert value.provider_worker_database_url.get_secret_value()
    assert not value.openai_api_key.get_secret_value()


@pytest.mark.parametrize("lease", [0, 301, True])
def test_worker_lease_bounded(lease):
    with pytest.raises(ValueError):
        ProviderTestWorker(None, None, "synthetic", lease_seconds=lease)


@pytest.mark.parametrize("args,expected", [(["--help"], 0), ([], 2), (["--maintenance-only"], 2)])
def test_worker_cli_has_no_default_live_or_legacy_key_dependency(args, expected, tmp_path):
    import os
    import subprocess
    import sys
    from pathlib import Path

    script = Path(__file__).resolve().parents[3] / "scripts/provider_worker.py"
    env = {
        k: v
        for k, v in os.environ.items()
        if not k.endswith("_DATABASE_URL") and k not in ("DATABASE_URL", "OPENAI_API_KEY")
    }
    env["OPENAI_API_KEY"] = "SYNTHETIC_NEVER_PRINT_247"
    result = subprocess.run(
        [sys.executable, str(script), *args],
        cwd=tmp_path,
        env=env,
        text=True,
        capture_output=True,
        timeout=15,
    )
    assert result.returncode == expected
    assert "SYNTHETIC_NEVER_PRINT_247" not in result.stdout + result.stderr
    if args == ["--maintenance-only"]:
        assert "Dedicated provider-worker login required" in result.stderr


@pytest.fixture
def facade_case():
    from types import SimpleNamespace

    from app.agents.provider import Generated
    from app.agents.provider_transport.contracts import CallBudget, Embedded

    raw = pins()
    raw["embedding"] = {
        **raw["embedding"],
        "provider": {**raw["embedding"]["provider"], "id": str(uuid4()), "sha256": "d" * 64},
        "credential_id": str(uuid4()),
    }
    parsed = ExecutionPins.model_validate_json(json.dumps(raw))

    class Admission:
        def __init__(self):
            self.authorized, self.completed = [], []

        def authorize(self, actor, claimed, snapshot, purpose):
            self.authorized.append((actor, claimed, snapshot, purpose))
            binding = snapshot.generation if purpose == "GENERATION" else snapshot.embedding
            return SimpleNamespace(
                spec=SimpleNamespace(
                    ref=binding.provider,
                    security_ref=binding.security,
                    credential_id=binding.credential_id,
                    purpose=purpose,
                    model=purpose + "-SYNTHETIC",
                    embedding_space=snapshot.embedding_space,
                    dimensions=3,
                ),
                budget=CallBudget(ref=snapshot.budget, timeout_seconds=5.0, max_output_tokens=100),
            )

        def complete(self, actor, claimed, purpose, resolved, **result):
            self.completed.append(result)

    class Factory:
        evidence_class = "SYNTHETIC_CONTRACT"

        def __init__(self):
            self.calls = []
            self.fail = False

        def create(self, resolved):
            parent = self

            class Port:
                def generate(self, payload, *, kind, budget):
                    parent.calls.append((resolved.spec.ref.id, "generate", kind))
                    if parent.fail:
                        raise ProviderError("provider_timeout", True)
                    return Generated({"synthetic": True}, {"input_tokens": 1, "output_tokens": 1})

                def embed(self, texts, *, budget):
                    parent.calls.append((resolved.spec.ref.id, "embed", len(texts)))
                    return Embedded(((1.0, 0.0, 0.25),), {"embedding_tokens": 1})

            return Port()

    admission, factory = Admission(), Factory()
    resolver = ProviderResolver(
        Keyrings(""), PolicyTrust("", "synthetic"), factory=factory, admission=admission
    )
    claimed = {
        "id": str(uuid4()),
        "lease_token": str(uuid4()),
        "provider_execution_pins": parsed.model_dump(mode="json"),
    }
    facade = resolver.for_job(claimed, actor=uuid4())
    return SimpleNamespace(
        facade=facade, claimed=claimed, pins=parsed, admission=admission, factory=factory
    )


def test_facade_keeps_generation_and_embedding_independent_with_frozen_lease(facade_case):
    e = facade_case
    original = e.claimed["id"]
    e.claimed["id"] = str(uuid4())
    assert e.facade.generate(
        {}, kind="PLAN", model="GENERATION-SYNTHETIC", max_tokens=10, timeout=1.0
    ).value == {"synthetic": True}
    vectors, usage = e.facade.embed(
        ["Synthetic"], model="EMBEDDING-SYNTHETIC", dimensions=3, timeout=1.0
    )
    assert vectors == [[1.0, 0.0, 0.25]] and usage == {"embedding_tokens": 1}
    assert e.factory.calls[0][0] == e.pins.generation.provider.id
    assert e.factory.calls[1][0] == e.pins.embedding.provider.id
    assert str(e.admission.authorized[0][1].id) == original
    assert len(e.admission.completed) == 2 and all(r["succeeded"] for r in e.admission.completed)


@pytest.mark.parametrize("change", ["model", "timeout", "tokens"])
def test_facade_rejects_call_overrides_without_endpoint_or_protocol_fallback(facade_case, change):
    e = facade_case
    args = {"model": "GENERATION-SYNTHETIC", "max_tokens": 10, "timeout": 1.0}
    args[{"model": "model", "timeout": "timeout", "tokens": "max_tokens"}[change]] = {
        "model": "OTHER",
        "timeout": float("nan"),
        "tokens": 101,
    }[change]
    with pytest.raises(ProviderError):
        e.facade.generate({}, kind="PLAN", **args)
    assert e.factory.calls == []


def test_facade_preserves_provider_error_and_records_failed_usage_without_retry(facade_case):
    e = facade_case
    e.factory.fail = True
    with pytest.raises(ProviderError, match="provider_timeout"):
        e.facade.generate({}, kind="PLAN", model="GENERATION-SYNTHETIC", max_tokens=10, timeout=1.0)
    assert len(e.factory.calls) == 1 and len(e.admission.completed) == 1
    assert e.admission.completed[0]["succeeded"] is False

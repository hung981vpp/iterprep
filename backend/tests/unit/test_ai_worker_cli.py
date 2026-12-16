"""Offline CLI composition: real resolver/admission, no SQL or provider execution."""

import importlib.util
import socket
from contextlib import contextmanager
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.agents.provider import ProviderError
from app.agents.provider_runtime.facade import PinnedProviderFacade
from app.core.settings import Settings

OWNER = uuid4()
CANARY = "SYNTHETIC_LEGACY_KEY_NEVER_LOG"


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


@pytest.fixture
def cli(monkeypatch):
    script = Path(__file__).resolve().parents[3] / "scripts/ai_worker.py"
    spec = importlib.util.spec_from_file_location("isolated_ai_worker_cli", script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    state = SimpleNamespace(
        databases=[],
        legacy_keys=[],
        scheduler=None,
        services=[],
        job={"id": str(uuid4()), "lease_token": str(uuid4()), "provider_execution_pins": pins()},
    )

    def forbidden(*args, **kwargs):
        raise AssertionError("Offline CLI test attempted network access")

    monkeypatch.setattr(socket, "create_connection", forbidden)
    monkeypatch.setattr(socket.socket, "connect", forbidden)

    class Database:
        def __init__(self, dsn, *, role):
            self.role, self.opened, self.closed = role, False, False
            state.databases.append(self)

        def open(self):
            self.opened = True

        def close(self):
            self.closed = True

        @contextmanager
        def transaction(self, actor, **kwargs):
            raise AssertionError("CLI composition unexpectedly executed SQL")
            yield

    class Legacy:
        def __init__(self, key):
            state.legacy_keys.append(key)

    def work(service, owner):
        assert owner == OWNER
        state.services.append(service)
        # Real resolver/typed pins/admission wiring; never invoke external adapters.
        state.resolved = service.resolver.for_job(state.job, actor=owner)
        return SimpleNamespace(status="SUCCEEDED")

    class Scheduler:
        def __init__(self, maintenance, service, **options):
            state.scheduler = (maintenance, service, options)

        def tick(self, stop):
            return {"outcomes": ["NO_JOB"]}

        def run(self, stop):
            raise AssertionError("No daemon expected")

    monkeypatch.setattr(module, "ModuleDatabase", Database)
    monkeypatch.setattr(module, "OpenAIProvider", Legacy)
    monkeypatch.setattr(module.AIService, "work_once", work)
    monkeypatch.setattr(module, "Scheduler", Scheduler)

    def run(*args, key="", agents=True, maintenance=False):
        settings = Settings(
            _env_file=None,
            agents_database_url="postgresql://tn_agents_api@db.example/postgres?sslmode=verify-full"
            if agents
            else "",
            maintenance_database_url="postgresql://tn_ai_maintenance_api@db.example/postgres?sslmode=verify-full"
            if maintenance
            else "",
            openai_api_key=key,
            ai_configuration_environment="synthetic",
        )
        monkeypatch.setattr(module, "Settings", lambda: settings)
        monkeypatch.setattr(module.sys, "argv", ["ai_worker.py", *args])
        return module.main()

    return state, run


@pytest.mark.parametrize("legacy_key", ["", CANARY])
def test_managed_owner_cli_uses_exact_pins_without_legacy_requirement(cli, capsys, legacy_key):
    state, run = cli
    run("--owner", str(OWNER), "--allow-live-provider-cost", key=legacy_key)
    assert isinstance(state.resolved, PinnedProviderFacade)
    service = state.services[0]
    assert service.resolver.admission.ai is service
    assert state.resolved.pins.context_sha256 == "c" * 64
    assert state.legacy_keys == ([CANARY] if legacy_key else [])
    assert all(d.opened and d.closed for d in state.databases)
    assert CANARY not in capsys.readouterr().out


def test_managed_scheduler_needs_no_legacy_key(cli):
    state, run = cli
    run("--scheduler", "--allow-live-provider-cost", "--concurrency", "1", maintenance=True)
    maintenance, service, opts = state.scheduler
    assert maintenance.role == "tn_ai_maintenance" and service.provider is None
    assert service.resolver.legacy is None and service.resolver.admission.ai is service
    assert opts["concurrency"] == 1 and state.legacy_keys == []
    assert all(d.closed for d in state.databases)


@pytest.mark.parametrize("legacy_key", ["", CANARY])
def test_legacy_job_still_requires_explicit_key(cli, legacy_key, capsys):
    state, run = cli
    state.job = {"model_config": {"policy": {"version": "ai-v1"}}}
    if legacy_key:
        run("--owner", str(OWNER), "--allow-live-provider-cost", key=legacy_key)
        assert state.resolved is state.services[0].provider
        assert state.legacy_keys == [CANARY]
    else:
        with pytest.raises(ProviderError, match="provider_resolution_unavailable"):
            run("--owner", str(OWNER), "--allow-live-provider-cost")
        assert state.legacy_keys == []
    assert all(d.closed for d in state.databases)
    assert CANARY not in capsys.readouterr().out


@pytest.mark.parametrize(
    "job",
    [
        {"model_config": {"policy": {"version": "ai-v2"}}},
        {"model_config": {"policy": {"version": "unknown"}}},
        {"provider_execution_pins": {}},
    ],
)
def test_invalid_managed_job_never_downgrades_with_ambient_legacy_key(cli, job):
    state, run = cli
    state.job = job
    with pytest.raises((ProviderError, ValidationError)):
        run("--owner", str(OWNER), "--allow-live-provider-cost", key=CANARY)
    assert not hasattr(state, "resolved")
    assert all(d.closed for d in state.databases)


@pytest.mark.parametrize(
    "args",
    [
        ("--owner", str(OWNER)),
        ("--scheduler",),
    ],
)
def test_explicit_execution_authorization_flag_remains_required(cli, args):
    state, run = cli
    with pytest.raises(SystemExit) as denied:
        run(*args)
    assert denied.value.code == 2
    assert state.databases == [] and state.legacy_keys == []


def test_missing_agents_capability_is_not_replaced_by_provider_key(cli):
    state, run = cli
    with pytest.raises(SystemExit) as denied:
        run("--owner", str(OWNER), "--allow-live-provider-cost", agents=False, key=CANARY)
    assert denied.value.code == 2 and state.databases == [] and state.legacy_keys == []


def test_api_still_starts_without_optional_modules_or_ai_credentials():
    from fastapi.testclient import TestClient

    from app.identity.dependencies import get_current_user
    from app.identity.principal import Principal
    from app.main import create_app

    app = create_app(Settings(_env_file=None))
    with TestClient(app) as client:
        assert client.get("/health").status_code == 200
        assert client.get("/v1/goals").status_code == 401
    app.dependency_overrides[get_current_user] = lambda: Principal(OWNER, uuid4(), None, None, None)
    with TestClient(app) as client:
        assert client.get("/health").status_code == 200
        for path in ("/v1/me", "/v1/goals", "/v1/admin/console/overview"):
            response = client.get(path)
            assert response.status_code == 503
            assert response.json()["detail"]["code"] == "database_unavailable"
        assert app.state.ai_service is None and app.state.assessment_service is None

"""Final business-result guards are separate from already settled provider calls."""

from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.agents.provider_transport.contracts import PrivateEndpoint
from app.agents.service import AIService
from app.assessment.repository import digest
from app.learning.context import ContextError


def test_private_finalization_rechecks_admission_current_and_pinned_without_touching_history(
    monkeypatch,
):
    import app.agents.service as module
    import app.rag.indexes.pins as pins_module

    url = "https://synthetic-node.synthetic-tailnet.ts.net/v1"
    endpoint = PrivateEndpoint(base_url=url, purpose="EMBEDDING", peer_addresses=("100.64.0.7",))
    pinned, admission, current = (uuid4() for _ in range(3))
    allowed = SimpleNamespace(private_endpoints=(endpoint,), denied_networks=())
    policies = {key: allowed for key in (pinned, admission, current)}
    queried = []

    class Connection:
        def execute(self, sql, args):
            assert "rag_policy" in sql and args[0] == "SECURITY"
            queried.append(args[1])
            return SimpleNamespace(fetchone=lambda: {"result": policies[args[1]]})

    service = AIService(
        None, None, resolver=SimpleNamespace(trust=SimpleNamespace(check_row=lambda row: row))
    )
    cfg = {"id": uuid4(), "version": 1, "settings": {"ai_agent": {}}}
    scope = {
        "generation": {"config": {"base_url": "https://public.example/v1"}},
        "embedding": {"config": {"base_url": url}, "security_id": pinned},
        "heads": {"security_id": current},
    }
    service.policy = lambda *args, **kwargs: (cfg, None)
    service.managed_scope = lambda *args, **kwargs: scope
    context = {"scope": "SYNTHETIC"}
    row = {
        "request_data": {"context_hash": digest(context), "context": context, "request": {}},
        "model_config": {"config_id": cfg["id"], "config_version": 1, "policy": {}},
        "provider_execution_pins": {},
        "provider_reservation": {"guard_security_id": admission},
    }
    monkeypatch.setattr(
        pins_module, "execution_pins", lambda *args: SimpleNamespace(model_dump=lambda **kwargs: {})
    )
    monkeypatch.setattr(module, "build_job_context", lambda *args: context)
    service.validate_pinned(Connection(), uuid4(), row)
    assert set(queried) == {pinned, admission, current}
    # An already settled fake call grants no permission to accept a later narrowed result.
    for identity in (pinned, admission, current):
        for denied in (False, True):
            policies[identity] = SimpleNamespace(
                private_endpoints=(endpoint,) if denied else (),
                denied_networks=("100.64.0.7/32",) if denied else (),
            )
            with pytest.raises(ContextError, match="private_endpoint_unavailable"):
                service.validate_pinned(Connection(), uuid4(), row)
            policies[identity] = allowed
    policies[current] = SimpleNamespace(private_endpoints=(), denied_networks=())
    queried.clear()
    service.validate_pinned(Connection(), uuid4(), row, historical=True)
    assert queried == []  # Auth-only narrowing never becomes historical data deletion.

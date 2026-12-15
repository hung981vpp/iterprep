"""Cross-client synthetic request fixtures must satisfy the actual backend contracts."""

import json
from pathlib import Path

import pytest

from app.agents.provider_configuration.contracts import (
    ConfigDraft,
    ImpactMutation,
    ProviderDraft,
    Reason,
    VerificationRequest,
)
from app.agents.provider_configuration.contracts import TestRequest as ProbeRequest
from app.core.settings import Settings
from app.main import create_app
from app.rag.indexes.contracts import Acceptance, BuildRequest, DraftBinding

ROOT = Path(__file__).resolve().parents[3]
CASES = json.loads((ROOT / "admin_web/test/fixtures/ai_contracts.json").read_text(encoding="utf-8"))
MODELS = {
    "create-provider": ProviderDraft,
    "test": ProbeRequest,
    "verify": VerificationRequest,
    "activate": ImpactMutation,
    "cancel-test": Reason,
    "retire": ImpactMutation,
    "revoke": ImpactMutation,
    "rollback": ImpactMutation,
    "create-config": ConfigDraft,
    "build": BuildRequest,
    "validate-index": Acceptance,
    "bind-index": DraftBinding,
}


@pytest.mark.parametrize("case", CASES, ids=lambda c: c["command"])
def test_admin_flutter_wire_request_matches_accepted_backend_contract(case):
    model = MODELS[case["command"]].model_validate_json(json.dumps(case["body"]))
    expected = dict(case["body"])
    if case["command"] == "create-provider":
        assert model.credential.bearer.get_secret_value() == expected["credential"]["bearer"]
        expected["credential"] = {"mode": "replace", "bearer": "**********"}
    assert model.model_dump(mode="json", exclude_unset=True) == expected
    paths = create_app(Settings(_env_file=None)).openapi()["paths"]
    path = "/v1/admin/ai/" + case["path"]
    for segment in case["path"].split("/"):
        if len(segment) == 36:
            path = path.replace(segment, "{identity}")
    assert "post" in paths[path]
    parameters = {p["name"] for p in paths[path]["post"].get("parameters", [])}
    assert "Idempotency-Key" in parameters or case["command"] in ("validate-index", "bind-index")
    if case.get("action"):
        assert "If-Match" in parameters

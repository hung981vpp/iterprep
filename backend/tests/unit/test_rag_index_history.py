"""Historical consumer contracts, no ACTIVE ai-v2 fixture or provider invocation."""

from contextlib import contextmanager
from types import SimpleNamespace
from uuid import uuid4

from app.agents.service import AIService
from app.learning.service import LearningService


def test_saved_result_get_selects_historical_validation_and_keeps_immutable_result():
    row = {
        "id": uuid4(),
        "status": "SUCCEEDED",
        "kind": "PLAN",
        "error_code": None,
        "result_ref": {"type": "PLAN_DRAFT", "draft": {"summary": "SYNTHETIC"}, "sources": []},
    }

    class Connection:
        def execute(self, sql, params=()):
            return SimpleNamespace(fetchone=lambda: {"ok": True} if "has_app_role" in sql else row)

    class DB:
        @contextmanager
        def transaction(self, *args, **kwargs):
            assert kwargs["read_only"]
            yield Connection()

    service = AIService(DB(), None)
    checked = []
    service.validate_pinned = lambda c, u, r, *, historical=False: checked.append(historical)
    result = service.get(uuid4(), row["id"])
    assert checked == [True] and result.result["draft"] == {"summary": "SYNTHETIC"}
    assert row["result_ref"]["draft"] == {"summary": "SYNTHETIC"}


def test_learning_policy_requests_historical_validity_for_saved_plan_consumers():
    from app.learning.contracts import LearningPolicy

    policy = LearningPolicy(
        version="learning-v1",
        purpose="TEST",
        accepted=True,
        evidence_ref="SYNTHETIC",
        practice_min_answers=1,
        practice_min_accuracy=1.0,
        require_unassisted=False,
        practice_seconds=600,
        hint_limit=2,
        family_policy="UNSEEN_EVER",
    )
    checked = []

    class AI:
        def policy(self, c, *, historical=False):
            checked.append(historical)
            return {"settings": {"learning_service": policy.model_dump(mode="json")}}, None

    service = LearningService(None, AI(), allow_test=True)
    assert service.learning_policy(None)[1] == policy and checked == [True]


def test_historical_policy_does_not_demand_todays_call_budget_or_heads():
    # Pure consumer contract, not a database ACTIVE-ai-v2 acceptance fixture.
    import sys
    from pathlib import Path

    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "integration"))
    import pytest
    from ai_fixture import policy

    generation_security, embedding_security = uuid4(), uuid4()
    raw = {
        "version": "ai-v2",
        "environment": "synthetic",
        "runtime_status": "A6_REQUIRED",
        "providers": {"generation": str(uuid4()), "embedding": str(uuid4())},
        "checks": {"generation": str(uuid4()), "embedding": str(uuid4())},
        "permits": {"generation": str(uuid4()), "embedding": str(uuid4())},
        "execution_budget_id": str(uuid4()),
        "equivalence_id": None,
        "index": {
            "id": str(uuid4()),
            "version": 1,
            "sha256": "a" * 64,
            "environment": "synthetic",
            "corpus_sha256": "b" * 64,
            "space_id": "synthetic",
            "space_sha256": "c" * 64,
        },
        "policy": policy().model_dump(mode="json"),
    }
    config = {"id": uuid4(), "version": 1, "settings": {"ai_agent": raw}}
    checked = []
    historical_scope = {
        "generation": {"security_id": generation_security},
        "embedding": {"security_id": embedding_security},
        "heads": None,  # No current new-call authority is needed for a saved result.
    }

    class Connection:
        def execute(self, sql, params=()):
            if "operation_configs" in sql:
                value = config
            elif "rag_ai" in sql:
                assert params[0] == "HISTORY_CONFIG"
                value = {"result": historical_scope}
            else:
                assert "rag_policy" in sql and params[0] == "SECURITY"
                value = {"result": {"id": params[1]}}
            return SimpleNamespace(fetchone=lambda: value)

    def trusted(row, *, require_current=True):
        assert not require_current
        checked.append(row["id"])

    service = AIService(
        None,
        None,
        allow_test=True,
        resolver=SimpleNamespace(trust=SimpleNamespace(check_row=trusted)),
    )
    assert service.policy(Connection(), historical=True)[0] == config
    assert checked == [generation_security, embedding_security]
    with pytest.raises(AssertionError):
        service.policy(Connection())  # Must request execution CONFIG, not historical readiness.


def test_historical_unavailability_has_a_safe_business_reason():
    import pytest

    from app.agents.service import AIError

    class Connection:
        def execute(self, sql, params):
            assert params[0] == "HISTORY_CONFIG"
            return SimpleNamespace(fetchone=lambda: {"result": {"unavailable": True}})

    with pytest.raises(AIError, match="managed_provenance_unavailable"):
        AIService.managed_scope(Connection(), uuid4(), historical=True)

"""Repeatable fixture evaluation, never a claim about live model quality."""

import hashlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from research.evaluation.ai_rag_evaluation import evaluate  # noqa: E402


def test_ai_evaluation_reproducibility_and_manifest_bytes(tmp_path):
    a, b = tmp_path / "a", tmp_path / "b"
    first, ma = evaluate(a)
    second, mb = evaluate(b)
    assert first == second
    assert (a / "deterministic-results.json").read_bytes() == (
        b / "deterministic-results.json"
    ).read_bytes()
    for path, manifest in ((a, ma), (b, mb)):
        for name, meta in manifest["artifacts"].items():
            assert hashlib.sha256((path / name).read_bytes()).hexdigest() == meta["sha256"]
    assert first["live_openai"] == "NOT_RUN_NO_APPROVED_BUDGET"
    assert first["metrics"]["recall_at_k"] == first["metrics"]["mrr"] == 1.0
    assert first["metrics"]["no_source_correct"]
    assert {x["case"]: x["status"] for x in first["generation_cases"]} == {
        "valid": "SUCCEEDED",
        "invalid_schema": "FALLBACK",
        "invalid_key": "FALLBACK",
        "unknown_source": "FALLBACK",
        "timeout": "FALLBACK",
        "quota": "FALLBACK",
        "no_source": "FAILED",
    }

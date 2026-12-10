"""Deterministic FAKE_PROVIDER + SYNTHETIC pgvector evaluation, never live model quality."""

import argparse
import hashlib
import importlib.metadata
import json
import platform
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "backend"), str(ROOT / "backend/tests/integration")]
from ai_fixture import chunks, question, request, setup_ai, source  # noqa: E402
from pg_support import Bridge, Database  # noqa: E402

from app.agents.contracts import QuestionDraft  # noqa: E402
from app.agents.provider import FakeProvider, ProviderError  # noqa: E402
from app.learning.context import build_context  # noqa: E402


class LexicalSyntheticProvider(FakeProvider):
    """Hand-built orthogonal vectors with declared ground truth, not OpenAI embeddings."""

    def embed(self, texts, *, model, dimensions, timeout):
        assert dimensions == 3
        self.calls.append({"operation": "embed", "count": len(texts), "model": model})
        result = []
        for text in texts:
            words = text.casefold().split()
            v = [
                float(sum(w.strip(".,") in group for w in words))
                for group in (
                    {"encapsulation", "objects", "object"},
                    {"sql", "database", "join"},
                    {"http", "request", "protocol"},
                )
            ]
            result.append(v if any(v) else [1.0, 1.0, 1.0])
        return result, {"embedding_tokens": sum(len(t.split()) for t in texts)}


def evaluate(output):
    if output.exists():
        raise FileExistsError("Use a new evidence directory")
    output.mkdir(parents=True)
    start = time.perf_counter()
    db = Bridge()
    try:
        e = setup_ai(db, lambda d, role="tn_assessment": Database(d, role), min_similarity=0.9)
        provider = LexicalSyntheticProvider()
        e.provider = provider
        e.ai.provider = provider
        e.ai.retrieval.provider = provider
        e.rag.provider = provider
        expected = {}
        for topic, text in (
            ("encapsulation", "encapsulation objects contain behavior and data."),
            ("sql", "sql database join combines relations."),
            ("http", "http request protocol defines communication."),
        ):
            entry, _, _ = source(e, text="SYNTHETIC owned source. " + text)
            expected[topic] = entry["id"]
        with e.agents_db.transaction(e.user) as c:
            context = build_context(c, e.user, e.goal, e.assessment)
        retrieval = []
        for query, topic in (
            ("encapsulation", "encapsulation"),
            ("object", "encapsulation"),
            ("sql join", "sql"),
            ("database", "sql"),
            ("http request", "http"),
            ("protocol", "http"),
            ("unknown concept", None),
        ):
            found, usage = e.ai.retrieval.retrieve(
                e.user, context, str(e.skills[0]), query, e.policy
            )
            target = expected.get(topic)
            rank = next(
                (i + 1 for i, x in enumerate(found) if x["source_version_id"] == target), None
            )
            retrieval.append(
                {
                    "query": query,
                    "ground_truth_topic": topic,
                    "returned_topics": [
                        next(k for k, v in expected.items() if v == x["source_version_id"])
                        for x in found
                    ],
                    "reciprocal_rank": 1 / rank if rank else 0.0,
                    "recall_at_k": float(rank is not None),
                    "no_source_expected": topic is None,
                    "no_source_observed": not found,
                }
            )
        cases = []
        timing = []
        refs = [r for r in chunks(e) if r["source_version_id"] == expected["encapsulation"]]
        for index, name in enumerate(
            (
                "valid",
                "invalid_schema",
                "invalid_key",
                "unknown_source",
                "timeout",
                "quota",
                "no_source",
            )
        ):
            valid = question(e, refs, stem=f"SYNTHETIC evaluation candidate {index}")
            emitted = []
            provider.errors = []
            provider.outputs = []
            if name == "invalid_schema":
                valid.pop("options")
            if name == "invalid_key":
                valid["correct_option"] = "UNKNOWN"
            if name == "unknown_source":
                valid["source_ids"] = [str(__import__("uuid").uuid4())]
            if name in ("timeout", "quota"):
                provider.errors = (
                    [
                        ProviderError("provider_timeout", True),
                        ProviderError("provider_timeout", True),
                    ]
                    if name == "timeout"
                    else [ProviderError("provider_quota")]
                )
            elif name != "no_source":
                provider.outputs = [valid, valid]
                emitted = [valid, valid]
            req = request(e)
            if name == "no_source":
                req = req.model_copy(update={"objective": "unrelated concept"})
            try:
                QuestionDraft.model_validate(valid)
                schema_valid = True
            except ValueError:
                schema_valid = False
            source_valid = all(x in {r["chunk_id"] for r in refs} for x in valid["source_ids"])
            previous = len(provider.calls)
            t0 = time.perf_counter()
            e.ai.create(e.user, req, __import__("uuid").uuid4())
            done = e.ai.work_once(e.user)
            generation_calls = sum(c["operation"] == "generate" for c in provider.calls[previous:])
            usage = db.execute(
                "select usage_data from app_private.ai_runs where id=%s", (done.id,)
            ).fetchone()["usage_data"]
            cases.append(
                {
                    "case": name,
                    "label": "FAKE_PROVIDER/SYNTHETIC",
                    "status": done.status,
                    "reason": done.error_code,
                    "generation_calls": generation_calls,
                    "structured_schema_valid": schema_valid if emitted else None,
                    "source_reference_valid": source_valid if emitted else None,
                    "validation_pass": done.status == "SUCCEEDED",
                    "usage": usage,
                }
            )
            timing.append({"case": name, "seconds": time.perf_counter() - t0})
        generated = [c for c in cases if c["structured_schema_valid"] is not None]
        metrics = {
            "retrieval_labelled_queries": 6,
            "recall_at_k": sum(r["recall_at_k"] for r in retrieval if not r["no_source_expected"])
            / 6,
            "mrr": sum(r["reciprocal_rank"] for r in retrieval if not r["no_source_expected"]) / 6,
            "no_source_correct": retrieval[-1]["no_source_observed"],
            "structured_valid_rate": sum(c["structured_schema_valid"] for c in generated)
            / len(generated),
            "source_reference_valid_rate": sum(c["source_reference_valid"] for c in generated)
            / len(generated),
            "generation_validation_pass_rate": sum(c["validation_pass"] for c in generated)
            / len(generated),
            "fallback_rate": sum(c["status"] == "FALLBACK" for c in cases) / len(cases),
            "failed_rate": sum(c["status"] == "FAILED" for c in cases) / len(cases),
        }
        deterministic = {
            "label": "FAKE_PROVIDER/SYNTHETIC",
            "live_openai": "NOT_RUN_NO_APPROVED_BUDGET",
            "assumptions": (
                "Orthogonal lexical fixture, deterministic fake generation/usage; "
                "not real embedding or LLM quality."
            ),
            "retrieval": retrieval,
            "generation_cases": cases,
            "metrics": metrics,
        }
        # All random DB UUIDs are removed from deterministic evidence; topic labels are stable.
        files = {}
        for name, value in (
            ("deterministic-results.json", deterministic),
            (
                "timing.json",
                {
                    "environment_dependent": True,
                    "seconds": time.perf_counter() - start,
                    "cases": timing,
                },
            ),
        ):
            (output / name).write_bytes(
                (json.dumps(value, indent=2, sort_keys=True, allow_nan=False) + "\n").encode()
            )
            raw = (output / name).read_bytes()
            files[name] = {"sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)}
        sources = [
            *Path(ROOT / "backend/app/agents").glob("*.py"),
            *Path(ROOT / "backend/app/rag").glob("*.py"),
            ROOT / "backend/app/learning/context.py",
            Path(__file__),
            ROOT / "backend/requirements-ai.lock",
            ROOT / "backend/app/core/database.py",
            ROOT / "backend/tests/integration/ai_fixture.py",
            ROOT / "backend/tests/integration/assessment_fixture.py",
            ROOT / "backend/tests/integration/pg_support.py",
            ROOT / "supabase/checks/backend-bridge.mjs",
            *sorted((ROOT / "supabase/migrations").glob("*.sql")),
        ]
        manifest = {
            "label": "FAKE_PROVIDER/SYNTHETIC",
            "live_provider": "NOT_RUN",
            "run": output.name,
            "artifacts": files,
            "commit_sha": subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
            ).strip(),
            "working_tree_dirty": bool(
                subprocess.check_output(
                    ["git", "status", "--porcelain"], cwd=ROOT, text=True
                ).strip()
            ),
            "database": "Isolated PGlite + pgvector; not native concurrency verification",
            "source_provenance": (
                "Authored SYNTHETIC/CC0 fixtures; no real/private question bank or participant data"
            ),
            "randomness": "DB UUIDs normalized out; no stochastic model or seed tuning",
            "versions": {
                "python": platform.python_version(),
                **{
                    x: importlib.metadata.version(x)
                    for x in ("langgraph", "openai", "boto3", "pydantic")
                },
            },
            "policy": e.policy.model_dump(mode="json"),
            "source_hashes": {
                p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                for p in sources
            },
            "expert_rubric_status": "PREPARED_NOT_SCORED",
        }
        (output / "manifest.json").write_bytes(
            (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode()
        )
        return deterministic, manifest
    finally:
        db.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result, manifest = evaluate(args.output)
    print(
        json.dumps(
            {
                "metrics": result["metrics"],
                "artifacts": manifest["artifacts"],
                "live_provider": "NOT_RUN",
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()

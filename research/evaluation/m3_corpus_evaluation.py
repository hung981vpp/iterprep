"""M3 corpus through existing RAG SQL with offline lexical vectors; no live AI quality claim."""

import argparse
import hashlib
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "backend"), str(ROOT / "backend/tests/integration")]
from ai_fixture import setup_ai  # noqa: E402
from pg_support import Bridge, Database  # noqa: E402

from app.agents.provider import FakeProvider  # noqa: E402
from app.agents.validation import validate_output  # noqa: E402
from app.learning.context import build_context  # noqa: E402
from app.rag.pipeline import ChunkPolicy, chunk_text  # noqa: E402
from app.rag.service import SourceInput  # noqa: E402

CORPUS = ROOT / "research/fixtures/m3-backend-python"


def tokens(text):
    return re.findall(r"[^\W_]+", text.casefold(), re.UNICODE)


class LexicalFixture(FakeProvider):
    """TF-IDF synthetic embedding port. Vocabulary sees texts, never expected source labels."""

    def __init__(self, documents):
        super().__init__()
        words = [set(tokens(text)) for text in documents]
        self.vocabulary = sorted(set().union(*words))
        self.idf = {
            word: math.log((1 + len(words)) / (1 + sum(word in d for d in words))) + 1
            for word in self.vocabulary
        }

    @property
    def dimensions(self):
        return len(self.vocabulary) + 1

    def embed(self, texts, *, model, dimensions, timeout):
        assert dimensions == self.dimensions and model == "SYNTHETIC-m3-tfidf-v1"
        vectors = []
        for text in texts:
            counts = Counter(tokens(text))
            row = [counts[word] * self.idf[word] for word in self.vocabulary]
            row.append(0.0 if any(row) else 1.0)
            vectors.append(row)
        self.calls.append({"operation": "embed", "count": len(texts)})
        return vectors, {"embedding_tokens": sum(len(tokens(t)) for t in texts)}


def evaluate(output):
    if output.exists():
        raise FileExistsError("Preserve evidence; choose a new output directory")
    output.mkdir(parents=True)
    manifest = json.loads((CORPUS / "manifest.json").read_text(encoding="utf8"))
    texts = [(s, (CORPUS / s["path"]).read_bytes()) for s in manifest["sources"]]
    for source, data in texts:
        assert len(data) == source["bytes"]
        assert hashlib.sha256(data).hexdigest() == source["sha256"]
    provider = LexicalFixture([data.decode("utf8") for _, data in texts])
    db = Bridge()
    try:
        e = setup_ai(
            db,
            lambda d, role="tn_assessment": Database(d, role),
            dimensions=provider.dimensions,
            embedding_id="SYNTHETIC-m3-tfidf-v1",
            embedding_model="SYNTHETIC-m3-tfidf-v1",
            min_similarity=0.01,
        )
        e.rag.provider = provider
        e.ai.retrieval.provider = provider
        sources = []
        chunks_total = 0
        for source, data in texts:
            body = SourceInput(
                title="SYNTHETIC / " + source["title"],
                origin_uri=source["references"][0],
                license_note=source["usage_note"],
                usage_evidence="SYNTHETIC SOFTWARE EVALUATION ONLY; " + source["source_key"],
                skill_ids=[str(e.skills[0])],
                framework_ids=[str(e.framework)],
                levels=["FRESHER"],
                technologies=["python"],
                content_type="text/markdown",
                text=data.decode("utf8"),
                chunking=ChunkPolicy(**manifest["chunking"]),
            )
            key = uuid4()
            row = e.rag.ingest(e.expert, body, key)
            assert e.rag.ingest(e.expert, body, key) == row
            e.rag.activate(e.expert, row["id"])
            expected_chunks = chunk_text(data, row["id"], body.chunking, "text/markdown")
            chunks_total += len(expected_chunks)
            sources.append({**source, "runtime_source_id": row["id"], "chunks": expected_chunks})
        assert len(sources) == 6 and chunks_total == 8
        with e.agents_db.transaction(e.user) as c:
            context = build_context(c, e.user, e.goal, e.assessment)
        observations = []
        guards = {
            "valid_citation": 0,
            "unknown_citation_rejected": 0,
            "wrong_skill_rejected": 0,
        }
        for source in sources:
            for query in source["retrieval_queries"]:
                found, _ = e.ai.retrieval.retrieve(
                    e.user, context, str(e.skills[0]), query, e.policy
                )
                rank = next(
                    (
                        i + 1
                        for i, r in enumerate(found)
                        if r["source_version_id"] == source["runtime_source_id"]
                    ),
                    None,
                )
                observations.append(
                    {
                        "query": query,
                        "expected_path": source["path"],
                        "returned_paths": [
                            next(
                                s["path"]
                                for s in sources
                                if s["runtime_source_id"] == r["source_version_id"]
                            )
                            for r in found
                        ],
                        "rank": rank,
                        "reciprocal_rank": 1 / rank if rank else 0.0,
                    }
                )
                for ref in found:
                    assert ref["locator"] and ref["text_hash"] and ref["source_checksum"]
                if not found:
                    continue
                value = {
                    "schema_version": 1,
                    "summary": "SYNTHETIC citation contract only",
                    "tasks": [
                        {
                            "skill_id": str(e.skills[0]),
                            "task_type": "STUDY",
                            "title": "Synthetic",
                            "content": "Read supplied excerpt",
                            "reason": "Software check only",
                            "completion_criteria": "Read",
                            "source_ids": [found[0]["chunk_id"]],
                        }
                    ],
                }
                validate_output(
                    value,
                    "PLAN",
                    context,
                    {},
                    [r | {"skill_id": str(e.skills[0])} for r in found],
                )
                guards["valid_citation"] += 1
                for name, change in [
                    ("unknown_citation_rejected", {"source_ids": [str(uuid4())]}),
                    ("wrong_skill_rejected", {"skill_id": str(e.skills[1])}),
                ]:
                    altered = json.loads(json.dumps(value))
                    altered["tasks"][0].update(change)
                    try:
                        validate_output(
                            altered,
                            "PLAN",
                            context,
                            {},
                            [r | {"skill_id": str(e.skills[0])} for r in found],
                        )
                    except ValueError:
                        guards[name] += 1
                    else:
                        raise AssertionError(name)
        no_source, _ = e.ai.retrieval.retrieve(
            e.user, context, str(e.skills[0]), "zzzzsyntheticunrelatedword", e.policy
        )
        assert not no_source
        foreign, _ = e.ai.retrieval.retrieve(
            e.user,
            context | {"framework_id": str(uuid4())},
            str(e.skills[0]),
            "Python",
            e.policy,
        )
        assert not foreign
        result = {
            "label": "OFFLINE_LEXICAL_FIXTURE / SYNTHETIC",
            "live_embedding_calls": 0,
            "live_generation_calls": 0,
            "sources": len(sources),
            "chunks": chunks_total,
            "queries": observations,
            "metrics": {
                "recall_at_3": sum(r["rank"] is not None for r in observations) / len(observations),
                "mrr": sum(r["reciprocal_rank"] for r in observations) / len(observations),
            },
            "citation_guards": guards,
            "no_source_pass": True,
            "scope_isolation_pass": True,
            "source_hashes": {s["path"]: s["sha256"] for s in sources},
            "limitations": (
                "Hand-built lexical vectors, TEST policy and isolated published measurement fix"
                "tures. Not Cloudflare retrieval quality, live AI output or real learner compet"
                "ency. Corpus remains UNREVIEWED outside this disposable test. All sources map "
                "to one isolated fixture skill for SQL scope testing; repo skill codes are pres"
                "erved as source metadata only."
            ),
        }
        raw = (json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode()
        (output / "results.json").write_bytes(raw)
        (output / "manifest.json").write_text(
            json.dumps(
                {
                    "results_sha256": hashlib.sha256(raw).hexdigest(),
                    "label": result["label"],
                },
                indent=2,
            )
            + "\n",
            encoding="utf8",
        )
        return result
    finally:
        db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = evaluate(args.output)
    print(
        json.dumps(
            {k: result[k] for k in ("label", "sources", "chunks", "metrics", "citation_guards")}
        )
    )

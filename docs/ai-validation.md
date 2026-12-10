# AI validation, evaluation and expert rubric — Phase 8

Validation layers must not be conflated:

| Layer | Deterministic checks | Meaning |
| --- | --- | --- |
| Structure | strict schema/extra fields, bounded text/options, unique option IDs/normalized text, key exists, distractor IDs match | PASS/INVALID can be verified |
| Scope | exact skill, level, technology, objective, requested practice difficulty; plan skills/prerequisite order | Server policy consistency |
| Grounding identity | citation in actual retrieved allowlist, correct skill mapping, active source/hash/locator/model at finalize | Valid reference identity, not proof every claim follows source |
| Duplicate | normalized stem exact match, stable candidate/run identity, same committed result once | Exact duplicate prevention only |
| Semantic quality | correctness, ambiguity, code behavior, explanation entailment, distractor plausibility, near-family identity | UNKNOWN_EXPERT_REQUIRED |

No code from generated output is executed. No classifier invents a b/IRT parameter from hint.
AI self-critique is not expert approval; Phase 8 does not pretend structural validation yields
PRACTICE_READY. New AI question is origin AI / ai_run_id / source evidence / DRAFT. No operational
approval, calibration, model likelihood or framework/config publication is created.

## Prompt injection boundary

Source text/objective are untrusted data in a user payload. System instructions belong to
server prompt version iterprep-grounded-v1. Responses API tools=[]; graph edges fixed, no tool
node, no shell/browser/DB supplied to LLM. Unknown source/skill/policy fields are rejected by
schema/deterministic checks. Injection fixture asks to reveal keys/run shell; test proves no
tool authority and unchanged server context, not real-model resistance to all attacks.
No private bank or answer keys are sent for retrieval/dedup. Duplicate predicate returns only
boolean, never content. Raw model context is not in logs/research artifacts or LangSmith tracing.

## Synthetic evaluation

`research/evaluation/ai_rag_evaluation.py` uses actual source pipeline / pgvector retrieval /
AI job/graph/finalizer, but **LexicalSyntheticProvider** supplies three orthogonal 3D topic
vectors and **FakeProvider** supplies predetermined generations/errors/usage. No OpenAI network
or R2 account access. Isolated PGlite DB and owned text fixtures; UUIDs are normalized away in
deterministic output. Top-k/relevance policy are explicitly SYNTHETIC.

Six labelled retrieval queries plus one no-match query. Generation cases: valid, malformed schema, invalid key,
unknown citation, timeout, quota and no sources. Record structured validity separately from
business validation, source-reference validity, fallback/failure rate, token counters and
runtime. Repeating full evaluation checks JSON bytes/SHA; timing is environment dependent.
SDK mock HTTP test additionally verifies real Responses JSON serialization/parse, strict wire
schema (all object keys explicit), no tools/store and annotation conversion. This is a transport
contract test, **not** a live OpenAI integration or quality evaluation.

Raw evaluation outputs/manifest/logs live under ignored output/research/phase8-ai-rag-v1.
Every artifact hash is computed from actual UTF-8/LF bytes. See [handoff](phase8-handoff.md) for
actual metrics/test/CI and [research README](../research/README.md) to rerun. Live provider and
real expert evaluation remain **NOT_RUN**; mock metrics cannot substantiate real AI quality.

## Prepared expert rubric — NOT SCORED

Each future reviewer records source version/chunk/locator, candidate revision/content hash,
prompt/model config version, independent reviewer identity/qualification and rationale.
Use ordinal 0–3 per criterion (0 unacceptable, 1 major revision, 2 minor revision, 3 acceptable),
with abstain/insufficient-source permitted. Threshold/acceptance workflow must be approved
before any operational use; this draft rubric does not automatically publish or approve.

| Criterion | Reviewer checks |
| --- | --- |
| Correctness | Exact correct option, all alternative interpretations, code/SQL semantics on authorized fixture if relevant |
| Relevance | Skill/objective/framework/technology match, educational value |
| Clarity | Unambiguous stem, one defensible key, readable language/code |
| Distractor quality | Plausible mistakes, no duplicate/obvious cue, internal tags supported rather than invented taxonomy |
| Grounding | Each factual claim/explanation supported by cited source/locator and source rights/current status |
| Level/difficulty | Appropriate practice level, no claim of calibrated IRT difficulty |
| Family independence | Near-duplicates/variants/open-assessment exposure, beyond exact-hash checks |

No rows are filled, no expert approval score fabricated. Future evaluation should use blinded
reviewers, report disagreement/abstention and actual sample sizes, avoid tuning on evaluation
set and separately report live model latency/usage/cost under an approved budget. Full learner
practice issuance and review-ready automation remain out of Phase 8.

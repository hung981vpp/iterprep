# Phase 8 final review: policy revocation and duplicate finalization

Accepted baseline: `e937f74f7bcbf8b224b5c3792b87776084415222`, PR
[#6](https://github.com/hung981vpp/iterprep/pull/6), branch `feat/ai-agent-rag`.
Focused source fix: `a9173924483a858fc44568064f6e9e7d293861cb`.
PR remains DRAFT/unmerged. No Cloud/VPS changes, live provider calls or Phase 9 implementation.

## P1: preflight and revocation

The same deterministic validation is now used at claim, immediately before external graph
execution, at finalization, and in the current GET read projection. It checks active learner/
account and ownership, current goal, published usable assessment evidence and immutable scope,
context hash, exact pinned config ID/version/policy, and registry provider/model/dimensions.
A retired config is not visible as ACTIVE; a replacement is rejected even if its settings
happen to match. No context/model/policy is substituted.

Invalid owned jobs terminalize FAILED with a classified reason and audit before provider
execution. Tests assert zero embedding **and** generation calls for retirement, withdrawn
assessment parameters, changed goal/context and a registry mismatch. Locked owners receive
403 before external execution; owner-scoped RLS deliberately does not become a global cleanup
capability. Remaining operational cleanup requirements are explicit below.

A new trigger-only exclusive policy fence `(247,9)` runs BEFORE STATEMENT for operation-config
writes. Shared creation/claim/preflight/finalization fences use policy -> source -> evidence ->
prerequisites -> run row, with existing quota/receipt locks preserved. No UPDATE grant is added.
Retirement/replacement is effective at commit: a finalizer behind retirement fails; retirement
behind finalization preserves the already committed historical result. Native tests prove
both orderings using separate PostgreSQL connections and actual blocking-PID assertions.

Preflight commits before external execution. Nothing claims an external request can be
retracted once sent; concurrent revocation after preflight can still incur provider usage.
Finalization must revalidate under the fences before accepting any business result. All DB
transactions/locks are released during network calls; the existing native no-open-transaction
assertion remains unchanged.

GET remains REPEATABLE READ READ ONLY and never rewrites terminal rows or immutable creation
receipts. It withholds stale draft content with an explicit reason. Historical SUCCEEDED is
not permission for future Learning consumption. Phase 9 must repeat transactional evidence/
context/config/source/provenance validation at consumption; this task adds no Learning API.

## P2: atomic known-duplicate outcome

The private sink still locks normalized exact stems and persists candidate plus source links
atomically, without general bank access. Its narrow return contract is now:

- UUID: inserted candidate or idempotently existing result for that run.
- NULL: only a known exact duplicate, after serialization and a fresh duplicate check.
- Exception: every unrelated invariant, permission, source, DB or trigger failure.

The terminal update plus sink runs inside a savepoint. NULL rolls that attempt back to the
outer locked RUNNING row; the lease is rechecked and FAILED/duplicate_question plus original
usage/validation/audit are committed together. The outer locks remain held. There is no extra
provider invocation, implicit generation retry or partial successful result. Audit failure or
an unrelated sink exception still rolls back the whole transaction; accepted rollback tests
are unchanged and new negative tests exercise these paths explicitly.

Question inserts/stem edits share the normalized-stem fence. If content authoring commits
first, the AI job terminalizes FAILED; if AI commits first, a different question key with the
same Phase-8 operational candidate stem is rejected. Existing ordinary expert/importer
semantics and same-key version edits are retained. This is exact duplication protection only,
not proof of distinct families or semantic correctness.

The two-job native test performs two fake generations with identical stems, holds the first
finalizer before commit, observes the second blocked at the real database lock, then releases
it. Assertions require exactly one candidate, SUCCEEDED/FAILED terminal outcomes, usage for
both jobs, exactly one finalize audit per run, and no further provider call on worker replay.
Two further controlled tests exercise content-authoring-first and AI-first orderings.

## Migration, scope and rollback

`20261210131313_ai_policy_revocation_duplicate_finalization.sql` is local/CI only. It adds two
trigger-only functions/triggers and replaces the existing narrow sink body. No new table,
column, enum, runtime login or privilege expansion is introduced. PUBLIC/anon/authenticated/
service_role execute remains revoked, including on trigger functions. Database tests verify
statement-level policy fencing and absence of agent UPDATE/bank/measurement/review privileges.

Stop creation/workers and drain/fail active jobs before a reverse migration. Restore the
original sink from `20261210114932_ai_agent_rag_runtime.sql`, then drop only the new triggers
and trigger-only functions with matching application rollback. Never leave the old caller
ignoring NULL. Preserve immutable jobs/candidates/receipts and all original constraints.
No migration or rollback has been applied to Cloud.

Changed source/test files:

| File | Responsibility |
| --- | --- |
| `backend/app/agents/service.py` | Shared pinned validation, short preflight, policy locks, read projection and duplicate savepoint |
| `backend/tests/integration/test_ai_rag.py` | Revocation/zero-call, registry, replacement, history, duplicate and rollback regressions |
| `backend/tests/integration/test_assessment_native.py` | Five controlled retirement/duplicate/content race cases |
| `supabase/checks/full-schema.test.mjs` | Private trigger capability and statement-lock invariant |
| New migration above | Policy retirement fence, authoring stem fence, narrow sink outcome |

Documentation: this report, `ai-job-lifecycle.md`, `ai-agent.md`, `implementation-status.md`
and `research/README.md`. Dependencies, provider graph/adapters, SDK lock, Rasch/EAP, Bayes,
GACAT, Assessment Service and Muse are unchanged.

## Verification

The accepted baseline was 608 backend including 52 native, plus 50 database/RLS. This review
adds 16 local integration cases, five native cases and one database invariant. No accepted
assertion is removed or relaxed.

| Verification | Actual outcome |
| --- | --- |
| Full source CI backend | 629 PASS, 0 FAIL, 0 SKIP; 574.07s, including 57 native PostgreSQL |
| Full local backend | 572 PASS, 0 FAIL, 57 native SKIP; 314.67s |
| Focused AI/RAG integration | 40 PASS; 90.04s |
| Database invariants/RLS | 51 PASS, 0 FAIL, 0 SKIP |
| Ruff check + format check | PASS, 113 Python files formatted |
| AI/RAG repeated evaluation | PASS; byte-identical and unchanged |

[Source CI run 48556005924](https://github.com/hung981vpp/iterprep/actions/runs/48556005924)
passed on source commit `a9173924483a858fc44568064f6e9e7d293861cb`: backend, database,
Mobile (66 tests), Admin (24 tests), Ruff, Rasch/Bayes/GACAT research smoke and AI/RAG evaluation.
The 57 native tests are included in 629, not added again. Native concurrency is verified in
CI; local PGlite is not reported as native PASS. Final documentation HEAD is verified by its
own CI run linked from the PR and evidence manifest.

An initial local run exposed incorrect new test expectations (`usage_data` defaults to SQL
NULL, not `{}`) and invalid fixture attempts to mutate frozen taxonomy. Fixtures now change
legitimate existing learning progress instead; rollback checks assert the actual untouched
NULL value. These were corrected test assumptions, not relaxed production guards. Initial
logs are retained separately from the verified rerun.

## AI/RAG evaluation and evidence

Post-fix `review-a` and `review-b` use actual production pipeline/pgvector/graph/job code with
explicit fake providers and synthetic lexical vectors. Deterministic files are byte identical
and unchanged from the accepted Phase-8 seven-case artifact:

`77c581ba180fe99b7f93c9d743305da8da21b10279cbc08be8b9d5ef7fee7a50` (5708 bytes).

| Synthetic metric | Observed value |
| --- | --- |
| Recall@3 / MRR (six labelled queries) | 1 / 1 |
| No-match handling | 1/1 |
| Structured output validity (four output cases) | 3/4 |
| Source references valid (four output cases) | 3/4 |
| Generation passes validation (four output cases) | 1/4 |
| Job SUCCEEDED / FALLBACK / FAILED | 1/7 / 5/7 / 1/7 |

These describe deterministic behavior coverage, not real embedding/LLM quality. Timing is
separate and environment-dependent; actual byte hashes are verified against each manifest.
The new final-review evidence lives under ignored `output/research/phase8-final-review-v1`.
Old Phase 4/6/7/8 artifacts and accepted ZIP remain intact; manifests change because source/
migration hashes and commit identity change, while numerical evaluation outputs do not.
Live OpenAI/R2: **NOT_RUN**. Expert rubric: **PREPARED_NOT_SCORED**.

## Required before Phase 9 / production

1. Scheduler, safe owner enumeration, recovery and deadline cleanup including locked/revoked
   owners require a reviewed narrow maintenance capability. Owner CLI/RLS alone cannot do
   this. Stale reservations must be released by bounded cleanup, not presumed released by a
   timestamp. This remains a production enablement blocker, not an implemented scheduler.
2. Add independent source-ingestion quota/reservation before paid external embeddings.
3. Draft consumption must recheck current evidence/context/source, config pin and provenance
   transactionally; a historical draft is not automatically usable.
4. AI question DRAFT is not PRACTICE_READY. Semantic correctness, source grounding and suitable
   review/validation must precede practice release. Structural validation is insufficient;
   no APPROVED/CALIBRATED/IRT or assessment bypass is introduced.
5. Explicit budget/resource authorization and configuration remain prerequisites for any live
   OpenAI/R2 smoke test. No deployment, private question data or real participant data is part
   of this handoff. Stop at PR #6 for final review; do not merge or start Phase 9.

Lock/savepoint semantics follow PostgreSQL's [explicit locking](https://www.postgresql.org/docs/17/explicit-locking.html)
and [savepoint](https://www.postgresql.org/docs/17/sql-savepoint.html) contracts; PostgreSQL 17
native CI is the verification boundary for controlled interleavings, not PGlite.

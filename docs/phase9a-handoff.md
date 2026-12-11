# Phase 9A handoff — Learning and reassessment backend

PR #6 was verified at exact accepted HEAD 7c7e3e6c2c8c7675e4f3201b79667d2c6d65b9e2,
with passing checks/clean mergeability/test-only workflows, marked ready and merged with
merge commit 3d57e4d21cedd164bb111d8ad0003cf2a76c8401. This branch is
feat/learning-reassessment from that main. The new PR stays DRAFT for review, not merge.

## Delivered scope

- Bounded scheduler/recovery/cleanup and table-blind maintenance capability.
- Independent rolling-attempt ingestion ledger reserved before paid embedding.
- Transactional PLAN/ADJUST consumption, learner-confirmed lifecycle/replacement, exact carry
  and evidence-based task/progress.
- Expert semantic release, owned practice/scoring/feedback/hints/reports/history without
  assessment ability mutation.
- Independent REASSESS, compatible comparison and parent-scoped DRAFT adjustment.
- Real service/HTTP/native scenarios with fake provider and isolated synthetic review fixtures.

No numerical engine, accepted research output, Muse question or production framework/model/
threshold/calibration is changed. No dependency upgrade, Phase 9B UI, Cloud/VPS change or
live OpenAI/R2 call is included.

## Architecture and migration

[Service](learning-service.md), [API](learning-api.md), [practice](practice-lifecycle.md),
[reassessment](reassessment.md), [operations](worker-operations.md) contain diagrams, errors,
privileges, lock order and non-destructive rollback requirements.

Three local/CI migrations add restricted maintenance functions/login, one ingestion ledger,
plan/practice snapshots and exact review/task/baseline guards. No historical backfill.
Practice readiness derives from immutable semantic release, avoiding edits to approved content.
Generic AI and INITIAL schemas stay compatible; internal scoped jobs and strict REASSESS extend
Learning without learner-selected policy or measurement inputs.

## Verification ledger

Accepted baseline: 629 backend PASS including 57 native PostgreSQL; 51 database/RLS PASS.
Exact final counts, source HEAD and CI are supplied in [Draft PR #7](https://github.com/hung981vpp/iterprep/pull/7)
and the separately delivered SHA-256 evidence ZIP (evidence/verification-summary.json).
Native PASS means PostgreSQL 17 CI, not local PGlite. Ruff covers backend, simulations,
evaluation/tools and CLIs. The source-stage local full run passed 623 cases with 69 native
skips; subsequent hardening adds two local cases and one native case. Database/RLS now
passes 56 cases, focused preflight/Learning regression 28, Ruff check/format 127 files.
The final full native and local rerun logs, not these incremental counts, establish handoff.

Two cardinality assertions reflect real additions: protected assessment-ID routes 11 to 12
(all still checked for 401), private tables 34 to 35 (all still checked for RLS). No accepted
numerical/security/concurrency assertion is removed or relaxed. Initial failure logs are kept
separately; a new ContentError needed its required HTTP status argument and exact route count
needed the new authenticated comparison route.

## Reproducible backend scenario

research/evaluation/learning_backend_scenario.py runs INITIAL -> eligible synthetic result ->
PLAN -> materialize -> confirm -> STUDY -> GENERATE -> isolated expert review/release -> practice
issue/answer/feedback -> progress -> independent REASSESS -> compare -> ADJUST -> confirm child.
It checks replay, family independence, exact provenance, actual carried progress and unchanged
assessment state during practice. The complete flow also runs through HTTP and native PostgreSQL.
All data/policies/reviews are SYNTHETIC/TEST; no private bank or participant data is read.

```powershell
backend/.venv/Scripts/python.exe research/evaluation/learning_backend_scenario.py --output output/research/phase9a-learning-v1/new-run
```

Each output directory must be new. Actual UTF-8/LF byte hashes and source/dependency/migration/
commit fingerprints are manifested. Deterministic semantic output excludes random IDs/time;
timing is separate. Repeat runs must match bytes. Phase-8 evaluation is rerun and compared to
its accepted result; all previous Phase 4/6/7/8 evidence remains intact.

## Limitations and review decisions

UNSEEN_EVER practice exclusions are deliberately conservative; depletion/pending review is
explicit, never permission to reuse assessment families. Expert review is MVP semantic gating,
not real expert validation evidence. Hashes do not solve all near-duplicates/hallucinations.
Completion/read/accuracy do not prove competency; comparisons report uncertainty, no significance
or percent improvement claim. Historical success is not perpetual draft usability.

Scheduler is implemented, not deployed. Production needs reviewed OPERATIONAL policies, TLS
logins, actual scheduling/monitoring/budget/reconciliation and live provider/storage tests.
Histories use bounded UUID-desc cursors with explicit version/time, not chronological UUIDs.
Flutter 9B must handle readiness/pending/stale/feedback states through safe contracts.

Stop at the new DRAFT PR for review. Do not merge, deploy or begin Phase 9B.


## Test and source inventory

| Area | Source/test responsibility |
| --- | --- |
| Queue/cleanup | agents/worker.py; integration/test_worker_ingestion.py; unit/test_learning_worker.py |
| Ingestion quota | rag/quota.py, rag/service.py; ingestion ledger migration; database invariants |
| Plan/progress | learning/service.py, context.py, contracts.py; integration/test_learning_service.py |
| Practice/release | learning/practice.py, questions repository/router/schemas; exact release migration |
| Reassessment/comparison | assessment service/repository/router/schemas/comparison.py; strict contract/unit/integration tests |
| Safe API | learning/router.py; security/test_learning_contract.py; full HTTP scenario |
| Native races | integration/test_assessment_native.py, real production transaction adapter and multiple connections |
| Reproducibility | evaluation/learning_backend_scenario.py; unit/test_learning_scenario.py |

All three migration filenames and every added/modified path are listed in the evidence
source-inventory.json and source snapshots. Dependencies and accepted mathematical engine
files are unchanged. .env.example includes the blank dedicated maintenance URL; no local .env
is staged. User .vscode/ is preserved outside this PR.

## CI failure history and resolution

The first source run (e7658b2) passed 691/692 cases; the new scheduler race timed out because
ingestion cleanup waited on the live claim's shared source fence before reaching enumeration.
The fix uses a nonblocking maintenance source try-lock and retries cleanup on a later bounded
tick. The original SKIP LOCKED/zero-second-provider-call assertions remain unchanged; no
sleep/timeout increase or skipped test hides the failure. Initial failure logs are retained.
A controlled expired-ingestion retry test separately proves cleanup returns promptly on a busy
fence and preserves charged old attempts. Source writes acquire their statement fence before
row locks; reservation takes quota before expiring ledger rows. Pre-embedding validation
rechecks account/exact policy/lease/registry and commits before external execution. Changed
source/manifest hashes are expected; deterministic scenario and Phase-8 evaluation stay identical.

## Final-review follow-up

The accepted initial handoff above is historical. Current temporal eligibility, stale plan
recovery and replay contracts are in [phase9a-final-review.md](phase9a-final-review.md).
Its evidence is a new package; the original ZIP and numerical studies are preserved.

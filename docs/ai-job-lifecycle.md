# AI job lifecycle, leases and quota — Phase 8

Reuse ai_runs / operation_configs / request_receipts / audit_events. Không Redis/RabbitMQ,
service_role hoặc broad bank write. `ai_runs.result_ref` lưu internal draft + provenance;
terminal run bất biến. Chỉ PLAN/GENERATE trong API mới; EXPLAIN/ADJUST chưa được expose.

```mermaid
stateDiagram-v2
  [*] --> QUEUED: owner + published evidence + immutable receipt + quota reservation
  QUEUED --> RUNNING: SKIP LOCKED claim, attempt_count++, token/lease
  RUNNING --> SUCCEEDED: exact lease/source/evidence/config validation
  RUNNING --> FALLBACK: valid nonpersonalized resources
  RUNNING --> FAILED: invalid/corrupt evidence or no valid fallback
  RUNNING --> QUEUED: lease expired, deadline and claim budget remain
  QUEUED --> FAILED: deadline / claim limit
  RUNNING --> FAILED: expired run recovery
```

## Sequence và transaction boundary

```mermaid
sequenceDiagram
  participant L as Learner
  participant API as FastAPI
  participant DB as Restricted PostgreSQL
  participant W as Owner-scoped worker
  participant G as LangGraph + OpenAI
  L->>API: POST ai/runs + Idempotency-Key
  API->>DB: short tx: authorize, context, quota, QUEUED, receipt/audit
  DB-->>L: immutable 202 acknowledgment
  W->>DB: short tx: FOR UPDATE SKIP LOCKED, lease token, claim count
  DB-->>W: pinned request/context/policy; commit
  W->>G: retrieve / generate / validate, bounded timeout/retries
  Note over W,G: No DB transaction, row/advisory lock during provider request
  G-->>W: draft, citations, usage, classified failure
  W->>DB: short tx: shared fences, lock run, verify token/deadline/config/context/sources
  W->>DB: terminal run + candidate sink + audit, one commit
  L->>API: GET owner job
  API->>DB: REPEATABLE READ READ ONLY, safe projection + live sources
  DB-->>L: DRAFT contract / candidate ID / fallback / error
```

Creation same key/body replays original QUEUED acknowledgment even after terminal completion;
GET polls current state. Same key/different body -> idempotency_conflict. Receipt includes no
raw context, answer key or provider config. RLS authorization is rechecked on every call.

Worker claim is owner-scoped, trusted CLI only. SKIP LOCKED prevents waiting on another worker;
no global RLS bypass. Dedicated NOINHERIT/NOBYPASSRLS login can SET exactly tn_agents. A lease may be shorter than the overall job deadline; each graph execution is bounded
by the smaller remaining lease/deadline, and retrieval/provider timeouts are clamped to it.
This permits real crash recovery before the immutable overall deadline. Attempt
count increments on successful claim only, token changes on recovery, per-call graph retries
are separate bounded generation_attempts. Ledger records claim count and prior_claim_usage_unknown
if a crash may have lost usage. Production scheduler/owner enumeration is not added in Phase 8.

Finalize must match RUNNING status, exact lease token, unexpired lease and deadline from DB
clock_timestamp, pinned operation config ID/version/settings still ACTIVE, context hash and
source pins. Deadline/lease predicates are checked before mutation; trigger also checks clock
at update. If response arrives too late, stale_ai_lease; next worker recovery marks FAILED,
no late content commit. No automatic lease renewal or deadline extension after generation.

Exactly-once provider invocation is **not** guaranteed: crash after paid request but before
commit can repeat an invocation. Claims × graph attempts bound the envelope; one run can commit
only one business result. DRAFT question ID/family are run-owned deterministic IDs. Candidate,
run result, citation links and audit share one transaction; audit/trigger failure rolls all back.
There is no direct agent INSERT/UPDATE grant on question bank, assessment states/results or reviews.

## Reservation versus cumulative quota

Existing reservation guard `(247,3)` sums QUEUED/RUNNING units per user/global. Terminal jobs
release concurrent reservation. That is **not** a lifetime/daily spending limit.

Phase 8 adds explicit rolling-window quota from versioned policy: quota_window_seconds,
user/global_quota_units and user/global_max_jobs. The same global advisory lock serializes
reservation/quota checks and job insert. Count **every created job in the window including
FAILED/FALLBACK/SUCCEEDED**, charging full declared reservation envelope conservatively. This
also caps user/system request rate over the declared interval. No automatic refund for
failed/unknown usage or reset on config version, no masquerading units as real currency.

`reservation_units` is operator-declared worst-case envelope for all query embeddings, bounded
claim attempts and generation retries/tokens. Prices/rates are not hardcoded or estimated from
fake tokens. usage_data records known token counts; actual_cost_known=false until billing data
exists. Crash unknown usage is explicit. Window units do not claim exact provider spend and do
not cover expert source-ingestion billing; that separate operational limit remains open.

Legacy ai_runs with no Phase 8 policy keep original reservation-only semantics for compatibility;
new API always requires complete validated policy/registry and inserts model_config.policy, so
cannot request legacy bypass. No historical job rewrite/backfill. Old runs are skipped by new
worker. Legacy schema tests keep their original assertions. This is a trusted runtime capability,
not a public raw SQL API.

## Migration and rollback

`20261210114932_ai_agent_rag_runtime.sql` is **local/CI only**. It adds:

- NOLOGIN tn_agents_api/tn_rag_api with exactly one SET capability each, no inheritance.
- Minimal tn_rag source/source_skill insert and role-scoped ACTIVE operation-config SELECT.
- Trigger-only source-withdrawal fence, bound-source media immutability, window quota/lease guards,
  source-media lookup and quota-history indexes.
- Boolean-only assessment eligibility/duplicate predicates and `persist_ai_candidate(run_id)`
  definer sink, granted only tn_agents; explicit owned successful GENERATE run, source pins,
  DRAFT provenance and duplicate guards. No key/answer bank SELECT or general bank INSERT grant.
  Existing deferred question readiness constraints are flushed inside this narrow definer sink
  before returning, then restored to DEFERRED; they stay enabled and are not weakened.

No table/column/enum added. The definer functions are fixed-SQL, search_path='', public/anon/
authenticated/service_role EXECUTE revoked; ownership and current active learner rechecked.
They are narrow capability transitions, not a workaround for failing RLS. Existing result,
question review/calibration and source immutability guards stay enabled. New generated candidates
remain DRAFT, so cannot satisfy practice/formal assessment eligibility.

Rollback after stopping new job creation/workers: drain/fail active runs, retain immutable
ai_runs/questions/receipts/sources for audit, revert runtime code only after new outputs are
handled. A reverse migration can drop new triggers/functions/index and revoke only new grants;
keep runtime roles NOLOGIN or revoke their SET membership before deletion if unreferenced.
Do not drop data or weaken existing guards; do not replay Phase 8 policies using old code.
No rollback/migration is applied to Cloud in this task, and no credentials are provisioned.

## Error categories

- 403 forbidden / 404 ai_run_not_found: owner/account/RLS.
- 409 assessment_evidence_unavailable/context_goal_unavailable, unknown immutable snapshot,
  ai_configuration_missing/invalid, embedding_registry_mismatch, idempotency_conflict.
- 422 unknown_skill/input schema invalid.
- 429 ai_budget_conflict for reservation/window quota.
- worker internal stale_ai_lease, source_withdrawn, configuration_changed, duplicate_question,
  finalization_invalid; provider-specific reasons recorded safely without raw SDK text.
- 503 unconfigured AI/RAG or database/provider unavailable; no fabricated successful response.

Read DTO status SUCCEEDED can have result withheld/source_withdrawn after withdrawal, without
changing immutable historical status. GET does not write. Safe logs store node/check/reason/
counts/known usage, not prompts, keys, retrieved text or raw private context.

# Phase 9B.3 — AI Learning Plan UI

## Implemented slice

Learning (`/learning`) and AI Agent (`/ai`) now share one goal-scoped learning workflow.
The AI tab is not a generic chat. Both screens use the existing authenticated FastAPI
contracts; neither talks to a provider, database or object store directly.

Vietnamese Warm Editorial/Cupertino/PaperCard/ActionButton, Be Vietnam Pro and the
existing application Liquid Glass wrapper/light-dark themes are preserved. Screens
support loading, empty goal/history, permission failures, unavailable AI, insufficient
evidence, pending/terminal jobs, stale plans and explicit recovery. No new dependency.

## Existing contracts used

Paths relative to `/v1`; the shared ApiClient supplies and rechecks the signed-in user.

| Request | UI responsibility |
| --- | --- |
| GET goals (existing Career feature) | Refresh the authenticated current goal before showing personalized actions. |
| GET catalog/frameworks/{framework} | Exact framework ID/version and task skill names; scope mismatches fail closed. |
| GET goals/{goal}/learning-readiness | Evidence/current-goal/policy readiness and server assessment ID; rechecked before a new generation request. |
| POST goals/{goal}/learning-plan-jobs | Explicit generation; body only assessment_id. |
| GET ai/runs/{run} | Current owned lifecycle and safe result type/error. Raw draft/context is not cached or rendered directly. |
| POST plans | Explicit materialization of a usable PLAN_DRAFT by exact ai_run_id. Existing backend revalidates provenance, evidence, sources and policy. |
| GET plans/{plan} | Restore selected draft/history; recheck exact draft ID/version/usability before confirmation. |
| GET goals/{goal}/active-plan | Restore active PlanView, server usability and progress. |
| GET goals/{goal}/plans | Bounded history with UUID cursor and explicit version/status; no assumption of chronological UUID order. |
| POST plans/{plan}/confirm or reject | Learner dialog and identity checks, stable key, then read current state after immutable receipt. |
| GET plans/{plan}/recovery-readiness | Current replacement readiness for stale ACTIVE plan, or reason/new assessment required. |
| POST plans/{plan}/replacements | Explicit replacement draft request from current server assessment pin; no automatic activation/carry. |

Readiness is not a promise that an external provider will execute. The server checks
provider/policy/quota admission on creation/execution. The UI communicates that boundary;
A6.2 remains pending. Permission failures are not reclassified as an empty plan.
503/provider failures are displayed safely, with no fake output or implicit fallback.

## State, restoration and replay

```mermaid
stateDiagram-v2
  [*] --> RefreshGoal
  RefreshGoal --> Readiness
  Readiness --> Queued: explicit generation and accepted job
  Queued --> Running: manual status refresh
  Running --> FailedOrFallback: server outcome
  Running --> DraftAvailable: server SUCCEEDED and PLAN_DRAFT
  DraftAvailable --> ReviewDraft: explicit materialization
  ReviewDraft --> Active: explicit learner confirmation
  ReviewDraft --> Rejected: explicit learner rejection
  Active --> Stale: source/evidence/policy no longer usable
  Stale --> DraftAvailable: explicit replacement and successful job
```

The Riverpod controller/repository are scoped to the authenticated API client and
current goal. A response from an obsolete account/repository/goal cannot update the
next scope. A confirmation dialog captures repository, auth snapshot, goal, plan ID
and version; changes invalidate its action. Server checks remain authoritative even
when changes occur after a client read. Separate GETs are not an atomic snapshot or
continuous revocation subscription.

A per-user/per-goal preferences journal stores **only** job/assessment/plan UUIDs and
pending command, target, body reference, UUID idempotency key, attempt count and journal revision. It
stores no AI prose, task output, provider configuration, token or source content.
Metadata is not trusted as authorization: every restore/mutation uses authenticated
server ownership/readiness checks. Corrupt metadata fails closed rather than silently
resetting replay identity. Existing unrelated preference keys are untouched.

The pending operation is successfully saved before dispatch. Navigation/restart reads
that metadata and server state without automatically sending another POST. Genuinely
uncertain outcomes keep the exact key/body. There are at most three client dispatch
attempts per pending operation (including the first), counted before dispatch and
preserved across reload/restart. Reaching this bound does not create a replacement
key or claim cancellation: the UI blocks new mutations and allows read reconciliation.
If the job ID was never acknowledged and all attempts remain uncertain, operator
assistance is needed; there is no receipt-lookup/job-list API to invent here.
Preferences storage is ordinary app persistence, not a claim of crash-proof fsync.

Definitive 4xx business rejections (excluding 408/499) clear pending state and read
current state; they do not leave a learner stuck in transport retry. Accepted immutable
receipts are acknowledgments, not the latest lifecycle: current GETs supply the view.
Failure to save a request prevents dispatch; failure after an uncertain POST preserves
replay protection. No exactly-once external invocation claim is made.

The existing server does not expose learner-wide job enumeration. Same-install job
restoration uses acknowledged run IDs or a saved pending request; jobs created on
another device or whose local journal was removed cannot be discovered through an
invented endpoint. Active plans and paged plan history are restored from the server
without local AI-output storage. Historical plans may be viewed explicitly, labeled
with usability; they do not become active instructions by being opened.

## Draft, citations, progress and recovery

Only server materialized PlanView is rendered as the actionable draft. Task title,
content/objective, reason, completion criteria, skill linkage and source locator /
version / chunk identity come from that contract. Text is rendered as plain text;
no arbitrary generated links, HTML, tool instructions or code execution. No fabricated
source URL or document-fetch endpoint is introduced. Sources withdrawn later are
rechecked by existing backend materialize/confirm/read guards.

Active task status and practice answered/qualifying/correct counts come directly from
the server. STUDY completion is not replaced by practice counts. No calculated progress
percentage, ability, target, theta, diagnosis or competency conclusion is generated.
Practice/task completion and reassessment UI remain outside this slice.

Stale ACTIVE plans retain history and expose their server reason/recovery-readiness.
Replacement requests preserve exact parent and assessment and create drafts only.
A usable new draft requires learner confirmation for atomic replacement. Stale DRAFT
can be explicitly rejected using the existing server contract, but cannot be confirmed;
rejection does not delete history or silently restore source validity.

## Validation and limits

- Full Mobile suite: 223 PASS / 0 FAIL / 0 SKIP (156 baseline + 67 new cases).
- Focused Learning API/journal/controller/widget suite: 67 PASS / 0 FAIL / 0 SKIP.
- Flutter analyze and Dart format check: PASS.
- Relevant backend DTO/security/learning/final-review/AI-RAG regressions: 80 PASS /
  0 FAIL / 0 SKIP in a disposable PGlite environment. Pytest cache plugin disabled
  for this run due to local Windows cache-path validation; no test/assertion disabled.
- Backend Ruff check / format check: PASS, 187 Python files.
- Existing optimized full CI/native PostgreSQL/RLS remains unchanged; its status is
  reported separately on the Draft PR. Local PGlite success is not native concurrency.
- Fixture screenshots: ignored `tmp/9b3-screenshots/{draft,active}-{light,dark}.png`.
  These are synthetic widget renders, not live provider or physical-device evidence.
- Live provider / operational ai-v2 activation / physical Android/iOS: NOT_RUN.

Test-only `mobile/test/fixtures/learning_contract.json` is validated against actual
Goal, JobDTO, PlanDraft and PlanView backend schemas. Synthetic ready/queued/draft
states are repository/HTTP fixtures only; no app fake-provider toggle or bypass of
activation/readiness triggers is introduced. All historical research artifacts remain.

PR #25 exact approved HEAD `f6af997157e41b16c4ed5a7b2e823cfec88ce35c` passed full
CI, was marked ready and merged at `89a75b382762f3d057966cd6e3f9997eaa8fd4fe`.
Main Checks also passed. This implementation starts from that main on
`feat/ai-learning-plan-ui`. No backend business code/migration, assessment algorithm,
policy threshold, Cloud/VPS/R2/CD configuration or `.vscode/` changes.


## Final review F01 — journal concurrency

Checkpoint reads and compare-and-set updates are serialized per account/goal across
journal/repository instances in the app's Dart isolate. Each successful write advances
an additive revision; legacy v1 records without it restore at revision zero without
resetting the pending key/body or consumed attempts. Staging and history-selection
writes compare the exact prior checkpoint, including revision, so an old clean
snapshot cannot replace a newer state even after another operation has been resolved.

Dispatch coordination survives controller/repository rebuilds. Same-operation retry
joins the existing flight, reserving no extra attempt or request. A different operation
waits for the scope's current flight, then revalidates its persisted identity before
any reservation or HTTP call. Local storage updates are short; no journal-update lock
is held while awaiting HTTP. No new dependency, endpoint or backend behavior is added.

Attempt reservation checks persisted command, target, key and assessment/body reference,
then increments the current count using CAS. Successful receipts may persist after
navigation only while that exact operation remains pending. Receipt persistence uses
the latest checkpoint, not captured controller data. A definitive rejection clears
only that operation's current reserved attempt. Any changed revision during those
writes fails CAS; an old ACK or failure cannot erase operation B or reset its count.
Controllers reload the journal/server after dispatch rather than writing old snapshots.

This is same-isolate controller coordination and restart-persistent replay metadata,
not an interprocess/browser-tab lock or crash-proof storage claim. Existing backend
idempotency/ownership remains authoritative. No automatic restart dispatch, key reset
or extra provider invocation is introduced.

F01 offline regressions use actual ApiLearningRepository, journal and preferences with
controlled HTTP/storage futures: rebuild/retry plus delayed ACK; repository recreation;
cumulative three attempts; A ACK/rejection after B staging; newer reserved attempt;
different-operation flight ordering; exact identity mismatch; navigation disposal;
restart/account-goal isolation; legacy v1 compatibility. Earlier API/widget assertions
are preserved. F01 verification is reported separately from the original handoff above;
backend and physical/live acceptance are not rerun or reclassified by this UI-only fix.


F01 final local verification: full Mobile **239 PASS / 0 FAIL / 0 SKIP**;
controlled concurrency suite **16 PASS / 0 FAIL / 0 SKIP**; Flutter analyze and
Dart format check PASS. Logs: ignored `tmp/9b3-f01-{mobile-full,concurrency,analyze}.log`.
No backend code changed, so prior backend results above are historical rather than
new F01 runs. Full unchanged CI remains the final merge gate. Live provider/device
acceptance remains NOT_RUN; Phase 9B.4 has not started.

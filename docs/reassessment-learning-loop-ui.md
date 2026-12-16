# Learner reassessment and adaptive learning loop — Phase 9B.5

## Scope

The Mobile task link now opens `/reassessment/:plan/:task?goal=:goal&baseline=:baseline`.
It binds the current goal, exact active plan/task and the plan's assessment baseline,
checks prerequisites/usability and reads server REASSESS readiness. Generation and
practice remain separate. No assessment algorithm, threshold, scale compatibility,
publication or milestone temporal rule is changed.

The existing Assessment question/results cards are reused with the authenticated
session/answer/next/pause/resume/cancel/finish contracts. INITIAL remains on its existing
route/controller; no new workflow substitutes INITIAL for REASSESS. Vietnamese Warm
Editorial, Cupertino, Be Vietnam Pro and inherited Liquid Glass navigation are retained.
Comparison and history use responsive light/dark layouts and explicit loading/errors.

## API contracts and the Session DTO gap

All paths below are authenticated `/v1` paths. UUID Idempotency-Key is stable per
mutation; the request body is retained exactly through uncertain outcomes.

| Method | Path | Query/body |
| --- | --- | --- |
| GET | `catalog/frameworks/{framework}` | Exact current-goal version and skill names |
| GET | `plans/{plan}` | Usability, ordered tasks, baseline and completed milestone pins |
| GET | `goals/{goal}/active-plan` | Verify the task's plan is the exact active plan |
| GET | `goals/{goal}/assessment-readiness` | `mode=REASSESS`, `baseline_id` |
| GET | `assessments/current` | Restore an open owned session; do not infer its mode |
| POST | `assessments` | `{goal_id, mode: REASSESS, baseline_id}` only |
| GET | `assessments/{id}` | Current safe Session DTO |
| POST | `assessments/{id}/answers` | `{item_id, option_id}`; stable option identity |
| POST | `assessments/{id}/{next,pause,resume,cancel,finish}` | Existing lifecycle contract |
| GET | `goals/{goal}/assessments` | `limit=20`, optional UUID cursor |
| GET | `assessments/{id}/comparison` | Same-scale comparison or typed rejection |
| POST | `tasks/{task}/complete` | `{assessment_id}`; never omit or choose a different assessment |
| POST | `plans/{plan}/adjustments` | `{assessment_id}` from the server-completed milestone |

Session does **not** expose INITIAL/REASSESS mode or baseline_id. These are not
inferred from measurement_mode (CALIBRATED/EXPLORATORY), local intent, option IDs,
creation time or the latest comparison. The adapter joins the exact Session ID and
goal against the authenticated history record containing immutable mode/baseline.
It checks this identity on restore and mutation receipts. Missing, conflicting or
malformed identity fails closed. A successful POST whose later identity lookup fails
remains uncertain with the same key/body; it is not cleared as a business rejection.

Lookup follows UUID-desc history pages with duplicate-page detection, bounded at
50 pages / 1,000 rows per lookup. Older unresolvable identity is explicitly unavailable;
no unsupported lookup endpoint, backend DTO change or guessed mode is introduced.
The task-local shortlist shows the first 20 goal-history rows that match its baseline.
The complete `/history` view has explicit raw-cursor pagination; pagination is not
claimed to be chronological. Reading history never issues or mutates an assessment.

The start API pins goal/baseline, not a learning-plan ID. The client validates its
exact plan/task context before start, while **server milestone completion** supplies
the authoritative exact plan/task/assessment/time binding. There is no separate
server temporal-milestone readiness endpoint. Client prerequisite checks and comparison
success are not presented as proof of temporal eligibility.

## Measurement versus learning milestone

```mermaid
flowchart TD
    A[Exact active plan and REASSESS task] --> B[Prerequisites and server readiness]
    B --> C[Learner explicitly starts REASSESS with baseline]
    C --> D[Existing assessment lifecycle]
    D --> E[Published compatible comparison or unavailable reason]
    E --> F[Learner requests exact assessment milestone completion]
    F --> G{Server temporal and evidence guards}
    G -->|rejected| H[Keep historical measurement; no milestone or ADJUST]
    H --> B
    G -->|accepted| I[TaskView COMPLETED plus reassessment_id]
    I --> J[Explicit ADJUST request]
    J --> K[Existing job / materialize DRAFT / citations]
    K --> L[Learner reviews and explicitly confirms]
    L --> M[Server atomically replaces parent plan]
```

A completed independent reassessment may remain a valid measurement/comparison while
being too early for this learning cycle. The client submits its exact assessment ID;
backend temporal guards decide whether it began after the required study/practice work.
Rejection preserves history and cannot unlock ADJUST. When readiness permits, an explicit
"Bắt đầu lần đánh giá lại mới" action starts a new independent session; it never rewrites
or automatically replaces the old measurement. No retry creates a new session/key to
hide a failed request.

The comparison renders server theta_before/after, SD, delta_theta, target, remaining
skill gap, evidence counts and MET/BELOW statuses without recomputing them. Unavailable,
unpublished, insufficient or incompatible evidence withholds the comparison. The safe
parser rejects invalid/nonfinite values, negative uncertainty, missing evidence,
duplicate skills and unsupported significance claims. Positive delta does not prove
causation, statistical significance or learning effectiveness. No invented improvement
percentage, practice-driven estimate or client threshold is used.

ADJUST is enabled only for an ACTIVE usable plan with one server-completed REASSESS
task carrying an explicit reassessment_id. The controller rereads the exact parent
version and pin before staging the request; the backend revalidates evidence/comparison,
current policy and temporal binding at admission. No client claim replaces those guards.
The existing Learning journal/job/draft/source/confirm workflow is reused. The server's
carried_from_id and counts are rendered; progress is never inferred or copied locally.
The parent remains ACTIVE while the adjustment is a draft, until explicit confirmation.

## Durable scope and concurrency

```mermaid
sequenceDiagram
    actor Learner
    participant UI as Reassessment controller
    participant Journal as Account/goal/plan/task/baseline journal
    participant API as Existing backend
    Learner->>UI: Explicit scoped action
    UI->>API: GET exact plan / readiness / session / history proof
    UI->>Journal: CAS stage operation and session pin
    UI->>Journal: Shared single-flight / CAS reserve attempt
    UI->>API: POST stable body and idempotency key
    API-->>UI: Receipt or business rejection
    UI->>API: Verify exact mode/baseline history when applicable
    UI->>Journal: CAS only while same operation still owns checkpoint
    UI->>API: GET current state after immutable receipt
    UI-->>Learner: Current results, comparison or safe failure
```

`iterprep.reassessment.v1` is scoped by account, goal, plan, task and baseline.
It stores identifiers, pending action/item/option or completion-assessment pin,
idempotency key, revision and consumed attempts only. No question text, answer key,
posterior, comparison, likelihood or raw context is persisted. The accepted shared
ScopedJournal queue/single-flight is reused without changing Learning/Practice keys.

Writes and reservations compare the exact current operation and revision. Controller
rebuilds join the same in-flight dispatch, late ACK/failure cannot overwrite operation B,
and a receipt after navigation may persist only for the operation still owning that
journal. The cumulative three-attempt bound survives rebuild/restart. A definitive
business rejection clears only its own current reserved attempt, then reconciles state;
an uncertain transport/receipt-validation failure retains same-key/body protection.
History selection uses CAS and is blocked while a mutation is unresolved. Storage locks
are not held across HTTP. This is same-isolate coordination, not a multi-process lock.

Current goal/account/repository epochs prevent late UI updates crossing scope. Sensitive
completion/cancel/finish confirmations also pin session snapshot, auth, goal and adapter.
A foreign INITIAL, other-baseline or other-goal current session blocks new task actions
and offers navigation to the existing session; it is never relabelled as REASSESS.

## Validation and evidence

- Full Mobile: **390 PASS / 0 FAIL / 0 SKIP** (321 prior tests, 68 new Reassessment
  cases and one additive ADJUST wire case in the existing enum-driven suite).
- New API/controller/widget suite: **68 PASS**, included in the full suite. Existing
  Learning F01 and Practice concurrency assertions remain unchanged.
- Relevant backend contracts/security/learning/temporal review/AI-RAG/assessment/final
  review: **120 PASS / 0 FAIL / 0 SKIP**, isolated disposable PGlite. Two new backend
  tests validate the safe Mobile fixture against actual strict DTOs; no business code
  or migration changes. Pytest cache disabled for local Windows path validation only.
- Flutter analyze and Dart format: PASS. Backend Ruff check/format: PASS, 189 files.
- Synthetic screenshots: ignored `tmp/9b5-screenshots/{reassessment,comparison}-{light,dark}.png`.
- Logs: ignored `tmp/9b5-{mobile-full,targeted,backend,analyze}.log`.

Controlled tests cover delayed ACK/controller rebuild, three consumed attempts,
late A result after B staging, same-key lost start/answer/completion/ADJUST receipts,
goal changes, exact history pagination, initial/foreign/baseline mismatch, no-history
proof, bad comparison values, unpublished evidence, prerequisites, unavailable scales,
server temporal rejection, explicit new independent reassessment and lifecycle restore.
Widget tests exercise the full synthetic loop through draft and explicit replacement
confirmation, cancelled confirmation on auth/goal changes, history, large text and
light/dark rendering. Fixtures are marked SYNTHETIC_CLIENT_CONTRACT_ONLY; they do not
activate providers, create real expert evidence or claim live learning effectiveness.

Full native PostgreSQL/RLS coverage remains the unchanged optimized CI gate, reported
against the PR HEAD. Local PGlite does not establish native concurrency. Live providers,
A6.2, real-device/native build and real learner end-to-end acceptance remain NOT_RUN.

## Merge provenance and limits

PR #27 exact approved HEAD `0315fa8e720d73bd87affa2d3c9594f690601083` passed full CI,
was marked ready and merged as `dfa1c7714b6aef7616f023b9442711f1771913b9`.
Local main was synchronized fast-forward. Main Checks 49581648021 and publish succeeded;
opt-in CD stayed skipped. This feature is on `feat/reassessment-learning-loop-ui`.

There is no atomic snapshot spanning multiple client GETs or push revocation feed;
server authorization and evidence/publication guards remain authoritative at mutation
and comparison. Server DTOs do not expose the full temporal pin or Session mode/baseline
in one read, so the proof/join and milestone limitations above are explicit. Clearing
local storage loses unresolved replay metadata; acknowledged history and current owned
sessions remain discoverable through existing reads. No background mutation/polling,
AI/provider call, schema, Cloud/VPS/R2/CD change, research rewrite or .vscode edit occurs.
Stop at the separate Draft PR for 9B.5 review; do not merge or begin another phase.


## Final review F01 — cross-route session ownership

The generic Assessment controller now resolves the exact authenticated history identity
before presenting a Session. Its HTTP adapter verifies the exact requested Session ID
and INITIAL mode again before every answer/lifecycle POST, including retries. A REASSESS
or unavailable identity cannot use the legacy mutation path. INITIAL wire contracts and
immutable-receipt reconciliation remain intact; no broad controller rewrite is made.

A verified REASSESS enters a gateway shared by Assessment and explicit History recovery.
The gateway first recovers its persisted account/session owner, or finds the unique
matching existing scoped journal (including an uncertain start). Only when none exists
may the exact active plan/baseline and unique REASSESS task establish a scope. Ambiguous
journals and conflicting pins fail closed. Eligible current-plan sessions render the
same ReassessmentScreen/provider and journal, rather than another mutation controller.
A historical session cannot silently select a different session already held by that
journal. Reassessment dispatch fences its session against the same immutable owner.

The additive account/session owner records contain IDs/scope only, not credentials,
results or measurement state. They do not replace server ownership/RLS/eligibility.
All previous journal keys, pending identities, revision CAS and three-attempt counters
remain unchanged. No lock spans HTTP. The coordination boundary is still one app isolate;
no distributed client-lock guarantee is claimed.

Foreign-goal, stale-plan or missing-plan sessions have a recovery-only view. For a known
scope, replay uses that exact pending mutation/key/body and original consumed attempts;
a new cancel cannot replace an uncertain answer/start/completion. Once resolved, an
explicit cancellation is staged through the same scoped journal. Historical terminal
sessions remain read-only unless a pending operation needs reconciliation. Confirmations
pin auth, adapter and session identity across navigation/account changes.

A verified REASSESS with no recoverable learning scope uses a dedicated cancel-only
account/session journal and exclusive RECOVERY owner binding. It cannot answer, complete
milestones or invent a learning scope. Same-key cancellation replay is bounded at three
attempts, survives repository recreation, validates receipt identity and retains its key.
An unacknowledged cancellation remains discoverable through the owner index even after
/current becomes null; a terminal receipt is not discarded. Independent scoped dispatch
is fenced while that session belongs to recovery. No automatic INITIAL or fallback
assessment is started. Unverifiable identity remains blocked until authenticated reads
can establish it; ambiguous ownership requires operator resolution.

F01 local verification: full Mobile **407 PASS / 0 FAIL / 0 SKIP**; **17 new ownership
regressions** cover legacy zero-POST denial for all REASSESS mutations, missing identity,
INITIAL compatibility, route switches during in-flight/uncertain requests, same-key/body
and cumulative bound, stale/foreign-goal recovery, historical read-only behavior,
unbound lost cancellation ACK, account isolation, competing owners and confirmation
invalidation. Flutter analyze and Dart format PASS; backend Ruff check/format PASS
(189 files). No backend business/schema/algorithm code changed, so the earlier 120 backend
results are historical rather than newly rerun for this client-only fix. Unchanged full
CI remains the native/database merge gate. Live/device checks remain NOT_RUN.

Logs: ignored tmp/9b5-f01-{full,ownership,analyze,format}.log. Design System worktree,
shared theme, .vscode and optimized CI are untouched. Stop at PR #28 final review; no
merge or Phase 9B.6 implementation is included.


### Final focused recovery review — terminal rejection

cancelUnbound handles only a definitive assessment_terminal rejection by authenticating
an exact-session GET, validating session/goal IDs and terminal status, and rechecking
REASSESS/baseline identity. That path persists resolved=true with outcome
TERMINAL_RECONCILED and the observed terminal_status. It does not set the successful
cancellation ACK or claim this request cancelled the session. Successful cancellation
receipts retain ack=true with outcome CANCELLED. Legacy ACK-only records remain valid.

Both settled forms stop pendingSession/current navigation from prioritizing that
recovery. The original key, consumed attempts and immutable RECOVERY owner remain;
repeated same-key calls cannot reopen or reset settled operations. Other rejections,
uncertain transport, failed GET, wrong identity, nonterminal state or failed identity
revalidation leave the request pending. No new provider request, retry fallback or
assessment is generated. The existing three-attempt limit remains in force.

Local verification: full Mobile 418 PASS / 0 FAIL / 0 SKIP; 11 focused terminal-recovery
regressions PASS; analyze/format and backend Ruff check/format PASS (189 files).
Regressions include another device completing/cancelling, failed reconciliation and
same-key restoration, lost successful cancellation ACK, settled-record immutability,
and current navigation returning to null or the actual current INITIAL session.
Logs: ignored tmp/9b5-terminal-{full,targeted,analyze,format}.log. Full unchanged CI
remains the final merge gate. No backend/Design System/theme/.vscode/infra changes.

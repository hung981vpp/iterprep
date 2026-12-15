# Learner Practice UI — Phase 9B.4

## Scope and server authority

The authenticated Mobile feature opens `/practice/:plan/:task?goal=:goal` from an
ACTIVE plan, or explicitly views task history from COMPLETED/SUPERSEDED plans.
The goal, framework/version, plan, task, skill, job and item remain exact server
identities. Task prerequisites and plan usability are read again before a new action;
the backend remains the final authorization, expiry, source and completion authority.
No backend business code, schema, algorithms, publication gates or CI configuration
changes are part of this slice.

Warm Editorial/Cupertino components, Be Vietnam Pro and inherited application themes
are reused. The global shell continues to own Liquid Glass navigation; this task
route does not add another glass renderer. Vietnamese task/question/feedback states
support light/dark layouts and larger text. No generated HTML, arbitrary source URL,
code execution or embedded provider call is introduced.

## Existing authenticated API contracts

All paths below are relative to `/v1`. Every mutation sends a UUID Idempotency-Key;
request bodies contain only the fields listed, never correctness, progress or ability.

| Method | Path | Input / use |
| --- | --- | --- |
| GET | `catalog/frameworks/{framework}` | Exact published skill names/version |
| GET | `plans/{plan}` | Task contract, usability, status, sources and server progress |
| GET | `tasks/{task}/practice-readiness` | PRACTICE readiness and reason |
| POST | `tasks/{task}/practice-generations` | `difficulty`: INTRODUCTORY, STANDARD or CHALLENGING |
| GET | `practice-generations/{job}` | Restored job/review/release state |
| POST | `practice-items` | `task_id`; explicit issuance only |
| GET | `practice-items/{item}` | Current item/evidence state and permitted feedback |
| POST | `practice-items/{item}/answer` | Stable `option_id` |
| POST | `practice-items/{item}/hint` | Empty object; bounded server source excerpt |
| POST | `practice-items/{item}/reports` | Fixed Vietnamese issue-category `reason` |
| GET | `goals/{goal}/practice-history` | `limit=20`, optional raw server UUID cursor |
| POST | `tasks/{task}/complete` | Empty object for STUDY/PRACTICE only |

The plan criteria display min_answers, min_accuracy and require_unassisted from the
server. Counts/status come from PlanView or the answered-item receipt. The client
neither determines completion nor computes competency. Accuracy criteria are displayed
as the configured ratio; theta is not converted to an invented score.

History pages are goal-wide on the existing API, filtered by exact task for display.
The next cursor uses the last raw server row, including rows from other tasks. Opening
history selects an existing item through GET; it never issues a replacement.

## Flow and recovery

```mermaid
stateDiagram-v2
    [*] --> Loading
    Loading --> ReadOnly: unusable plan / blocked prerequisite / completed task
    Loading --> Ready: current usable task
    Ready --> Pending: explicit action + durable CAS checkpoint
    Pending --> Reconcile: acknowledged receipt / definitive business rejection
    Pending --> Retryable: uncertain response
    Retryable --> Pending: same key and body / attempts below three
    Reconcile --> Loading: journal + authoritative GET
    Ready --> Loading: explicit refresh / history selection
    ReadOnly --> Loading: explicit refresh
```

```mermaid
sequenceDiagram
    participant Learner
    participant UI as Practice controller
    participant Journal as Account/goal/plan/task journal
    participant API as Existing backend
    Learner->>UI: Explicit issue / answer / hint / report / complete
    UI->>API: Reload exact plan/task/item readiness
    UI->>Journal: Stage exact operation with revision CAS
    UI->>Journal: Join single-flight; CAS reserve one attempt
    UI->>API: POST stable key + body
    API-->>UI: Immutable receipt or typed rejection
    UI->>Journal: CAS only if same operation still owns checkpoint
    UI->>API: GET current task/item/job/history
    UI-->>Learner: Server feedback and current progress
```

The extracted `core/storage/scoped_journal.dart` preserves the accepted Learning
journal namespaces/serialization and supplies its same-isolate queue/single-flight
to Practice. No dependency is added. Practice has its own v1 namespace scoped by
account, goal, plan and task. Journal contents are identifiers, revision, pending
command/key/body argument and consumed attempts only; no question, answer key,
feedback, source excerpt or AI context is stored locally.

Attempt reservation, definitive-rejection clearing and receipt persistence compare
the currently persisted exact command/target/key/argument and revision. A delayed
ACK may persist after navigation only while that operation still owns the journal.
It cannot erase a later operation. Same-operation retries across controller/repository
rebuilds share the in-flight Future, including ephemeral hint receipts. Consumed
attempts survive restart, with a cumulative limit of three. Different operations wait
for the existing scope flight, then revalidate before dispatch. No storage lock spans
HTTP. Failed durable staging prevents POST. Backend receipts remain authoritative;
this is not interprocess/browser-tab locking or exactly-once external execution.

An uncertain POST retains its exact pending request; explicit retry replays the same
key/body. Definitive rejection clears only its own reserved attempt, then reloads
current server state. No error path automatically generates or issues another item.
Account/goal changes invalidate controller work and confirmations. New actions also
recheck the plan/item before dispatch. Local expiry is advisory; server time wins.

## Feedback, sources and task completion

- ISSUED/VOID payloads never render feedback even if an unexpected feedback field is
  present. Only ANSWERED feedback can display selected/correct options, explanation,
  grounding references and server counts. Correctness is never recomputed locally.
- Withdrawn evidence, VOID and expired items have distinct non-answerable states.
  Historical answered feedback is labelled historical when evidence is no longer
  current. Source locators are displayed as plain text, not invented download links.
- A hint is the server's SOURCE_EXCERPT response with its count/source reference.
  The text is ephemeral; after restart only the item/count is restored. There is no
  fabricated hint-read endpoint or automatic POST that would consume another hint.
- AI generation success is separate from expert review/release. DRAFT is not issued;
  the UI shows review/readiness reasons. Issuance selects the eligible bank item and
  does not promise the just-generated candidate.
- STUDY completion requires explicit confirmation. PRACTICE completion requests the
  server criteria check; failed criteria do not become a local completed state.
- REASSESS keeps the exact task and presents an unavailable next-step notice. It does
  not start INITIAL, submit completion, reuse practice posterior or implement 9B.5.

## Validation evidence

At this handoff (isolated synthetic HTTP/preferences/widget fixtures):

| Check | Actual result |
| --- | --- |
| Full Mobile suite | 321 PASS / 0 FAIL / 0 SKIP (239 baseline + 82 Practice cases) |
| Focused Practice API/controller/widget suite | 82 PASS / 0 FAIL / 0 SKIP |
| Accepted Learning F01 concurrency suite after helper extraction | 16 PASS / 0 FAIL / 0 SKIP (also in full suite) |
| Backend DTO/security/learning/final-review/AI-RAG regressions | 81 PASS / 0 FAIL / 0 SKIP |
| Flutter analyze / Dart format | PASS |
| Backend Ruff check / format | PASS; 188 Python files |

Controlled futures test controller rebuilds, same-flight retry, delayed ACK, newer
operation ownership, lost issue/answer/hint/report/completion receipts and cumulative
attempts. Other regressions cover scope/permission changes, prerequisites, plan changes,
expiry, withdrawal before/after preflight, stable option IDs, server grading, review
blocking, history pagination, server criteria and responsive large-text layouts.
Existing assertions are retained. Backend additions are tests only: safe fixture DTO
validation and missing authenticated route cases. No backend production code changes.

Local backend runs used disposable PGlite; pytest cache was disabled for Windows
cache-path validation, with no test/assertion disabled. Full unchanged CI runs the
native PostgreSQL/RLS regressions separately; local results are not native concurrency
evidence. CI status is reported against the PR's exact HEAD, not presumed PASS here.

Ignored logs: `tmp/9b4-{analyze,mobile-full,targeted,backend}.log`.
Screenshots: `tmp/9b4-screenshots/{question,feedback}-{light,dark}.png`; synthetic
widget captures, not real learner/device/provider evidence. The JSON contract fixture
is a visibly labelled synthetic SQL example, not Muse or a private bank export.

## Limits and review boundary

Same-install restoration uses persisted job/item IDs or the saved pending request.
The backend has no learner-wide generation-job enumeration or current-item-by-task
endpoint. Clearing local storage or another device's unacknowledged job cannot be
reconstructed through an invented API; acknowledged history remains discoverable.
Refresh is explicit; there is no background polling or implicit mutation on restart.

A withdrawn, unexpired ISSUED item may require backend/operator resolution: there is
no learner cancel-item contract. The UI does not fake a VOID transition or submit a
fabricated answer to force another item. There is no atomic snapshot across the
separate GETs or push revocation subscription; every mutation retains backend guards.

Live provider/A6.2, operational ai-v2 activation, physical Android/iOS and native
build/device acceptance remain NOT_RUN. No production fixture switch or readiness
bypass exists. No Cloud/VPS/R2/CD changes, migration, private bank, credentials or
research artifacts are included. `.vscode/` and optimized CI are preserved.

PR #26 passed full CI at accepted HEAD `64da0249eac185c0e76f41c8c82e536e16891627`,
was marked ready and merged by merge commit `0cd20d6045a5eb224072aa2f19f082adf9bf44a8`.
Local main was synchronized fast-forward before branch `feat/learner-practice-ui`.
Main Checks and image publish succeeded; opt-in CD remained skipped. Stop at the
separate 9B.4 Draft PR. No merge of that PR or start of 9B.5 is authorized here.

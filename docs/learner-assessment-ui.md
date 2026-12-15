# Phase 9B.1 - Learner Assessment UI

Review scope: INITIAL assessment UI against the existing safe Phase 5-9A contracts.
Live Embedding acceptance remains independently blocked; see
[A6.2 preparation PR](https://github.com/hung981vpp/iterprep/pull/23).
No fixture provider or question-bank switch is included in the app.

## Composition and behavior

The existing /assessment tab uses the established Cupertino/Warm Editorial components,
Be Vietnam Pro and light/dark theme. Production composition now uses the authenticated
ApiClient-backed assessment repository. Synthetic repositories and wire fixtures are
in test/ only. No assessment engine, API, schema, quota or backend authorization changes.

The screen checks readiness and restores the current session before enabling INITIAL.
Missing goal, loading, empty current session, failed read, unavailable/insufficient bank
and ready state remain distinct. It cannot infer an empty session from a failed GET.
The learner must explicitly start; client cannot choose measurement policy, algorithm,
synthetic mode or parameters. Existing open sessions are resumed rather than replaced.
A session belonging to the previous goal is labeled before a new goal can start.

Issued question rendering preserves exact stable option IDs, plain code snippet and
server expiry metadata. Selection does not send an answer until confirmation by the
submit button. No correctness, explanation, distractor/likelihood/trace/posterior or
candidate pool is exposed. The client sends only item_id/option_id and an idempotency
key. Pause/resume/cancel/next/conditional finish use existing endpoints. Pause does not
extend deadlines; the server remains authoritative for expiry, issuance and stop policy.
Cancellation/finish require confirmation bound to the repository, auth snapshot and
exact session view observed before the asynchronous dialog.

```mermaid
stateDiagram-v2
  [*] --> Loading
  Loading --> NoSession: GET current = null
  Loading --> Active: restored
  Loading --> Paused: restored
  Loading --> ReadError: failed GET
  NoSession --> Active: readiness + explicit INITIAL
  Active --> Sending: option ID + stable key
  Sending --> Uncertain: transport failure
  Uncertain --> Sending: manual same-body/key retry
  Sending --> Syncing: immutable receipt
  Syncing --> Active: consistent GET
  Syncing --> Completed: consistent GET
  Active --> Paused: server pause
  Paused --> Active: server resume
  Active --> Cancelled: confirmed cancel
  Paused --> Cancelled: confirmed cancel
```

Each mutation is single-flight. An uncertain in-memory request retains its exact closure/
key/body, disables competing submissions and has a manual retry. Successful immutable
receipts are acknowledgements, not current state: the controller GETs the exact session
before enabling further interaction. Known business rejection (expiry, withdrawal,
stale item, stop condition) triggers read reconciliation without automatically repeating
mutation. GET failure keeps controls blocked until synchronization succeeds. No hidden
POST retry is introduced. State/repository changes discard late responses via an epoch
check; auth ownership remains enforced by ApiClient and backend IDOR/RLS.
Pending UI intents live in memory only. App restart/tab disposal restores server state;
it does not serialize private question/result data into preferences. Server item-lock,
receipt and one-update guards remain necessary; this UI is not exactly-once transport.

COMPLETED is separate from result_available. Unpublished/cancelled/exploratory results
cannot show MET/BELOW or a fabricated score. Only published calibrated results render
safe per-skill status, evidence count, theta and SD supplied by the backend. No percent
correct, client-computed theta or statistical-improvement claim is introduced. Names
come from the existing exact framework catalog detail if available; otherwise neutral
numbered skill labels avoid guessing a name from a UUID. Retired catalog detail may
be unavailable without altering the immutable measurement result.

## API mapping

Paths are relative to the existing API base ending /v1; no double /v1 prefix.

| Action | Contract |
|---|---|
| Readiness | GET goals/{goal}/assessment-readiness |
| Restore / synchronize | GET assessments/current or assessments/{id} |
| Start | POST assessments {goal_id, mode: INITIAL} |
| Answer | POST assessments/{id}/answers {item_id, option_id} |
| Lifecycle | POST assessments/{id}/{pause,resume,cancel,next,finish} |
| Skill display names | GET catalog/frameworks/{exact_framework_id}, display metadata only |

All POSTs use Idempotency-Key. No new endpoint, role, secret or permission is introduced.
The parser copies the safe public DTO fields, validates supported status/mode, option
identity and finite published numeric values, and withholds unpublished results.
Sanitized business errors have Vietnamese messages. Readiness never overrides server
eligibility; the current real bank may correctly refuse assessment until review,
framework publication, calibrated parameters and compatible policies are available.

## Verification and limits

Tests cover readiness refusal, explicit start, question/code/choice rendering, stable
option identity, double-submit locking, same-key uncertain retry, old receipts followed
by GET, pause/resume/cancel, expiry reconciliation, late response/session replacement,
confirmation invalidation and unpublished/exploratory result withholding. Responsive
portrait/landscape and light/dark widget cases exercise existing components. The safe
synthetic JSON fixture is validated against real backend Readiness/Session schemas;
no private answer bank is committed. Review screenshots are isolated fixture renders
under ignored tmp/9b1-screenshots, not physical-device captures.

Full mobile analyze/tests and relevant backend contract/security checks are reported
at the PR HEAD. Existing legacy-goal preservation and unavailable-assessment assertion
remain; their offline HTTP adapter now explicitly returns the new readiness/current
read contracts. Real learner/database end-to-end, native iOS/Android device testing,
provider acceptance, plan/practice UI, reassessment/comparison/history navigation and
production deployment are not claimed by this review slice. Do not bypass readiness
to make the real app show synthetic assessment questions.


## Focused review: rejection reconciliation and terminal exit

ApiFailure retains only the sanitized HTTP status alongside its existing safe message/
code. Received 4xx rejections are definitive, except timeout/closed-request statuses
408 and 499; absent response status, 5xx and transport failures remain uncertain.
Repository translation preserves that status. A business code alone on an uncertain
503 does not authorize discarding the request key. Definitive start/lifecycle/answer
rejection clears the pending intent and GETs current session plus refreshed readiness,
including assessment_already_open and assessment_not_paused. It does not repeat a POST.
Genuinely uncertain retries retain the same key/body and stay single-flight.

Terminal results now have an explicit "Về phiên hiện tại" action. It clears only the
local result view, reads GET current (rather than the old terminal ID), and refreshes
readiness for the current goal. It never starts a session or changes historical results.
COMPLETED and CANCELLED old-goal regressions save a different current goal before the
old session terminates, then verify the exit returns to that goal without another start.
Existing receipt/current snapshot and uncertainty assertions remain unchanged.

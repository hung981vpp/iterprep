# Phase 9B.7 — End-to-end acceptance scenarios

**PREPARATION ONLY — all real product scenarios below NOT_RUN.**
Read [readiness and blockers](product-acceptance-readiness.md) and
[explicit live approval](a62-operator-approval-checklist.md) first.
No feature extension, new threshold, fixture runtime switch or automatic activation.
Gemini owns Stage 3 UI/UX; this contract describes behavior/data/permissions, not styling.

## Environments, actors and evidence

Three separate tracks:
1. OFFLINE_SYNTHETIC: isolated disposable DB + existing fake-provider tests; never live
   compatibility, real calibration, expert validation or user-study evidence.
2. AUTHORIZED_ISOLATED_LIVE: approved provider probes only, synthetic payloads; no real
   learner/private bank context. Source/storage/corpus calls require separate permission.
3. REAL_PRODUCT_ACCEPTANCE: approved target, legitimate content/measurement/policy,
   active sources/providers/indexes and explicitly approved user/data/spend scope.
   This cannot be claimed from track 1 or four A6.2 probes.

Actors: learner L1, another learner L2, Expert-only E1, Admin-only A1, combined AE1 and
locked account X1. Set up real accounts/roles only under separate operator authority.
Keep at least one recoverable Admin. Destructive revocation/last-Admin/withdrawal tests
run in isolated synthetic targets, not a real account without explicit approval.

For every case capture test ID/track/target/source SHA, UTC time, role class (pseudonymous),
goal/framework/config/assessment/plan/task/item/version IDs, safe HTTP/error codes,
expected vs observed result, redacted screenshots, audit/receipt reference and reviewer.
Use PASS/FAIL/BLOCKED/NOT_RUN. BLOCKED does not mean passing a happy path.
No JWT, credentials, answer banks, private traces, posterior weights, provider headers or
raw context in artifacts. Hash sanitized evidence bytes and keep timing separate.

## Readiness gate (run before the business loop)

| ID | Action | Required observation |
| --- | --- | --- |
| ENV01 | Check actual API/image/source and local/client routing | /health 200 is liveness only; exact intended image/HEAD recorded, API origin/CORS correct; emulator reverse if used |
| ENV02 | Real Google/GitHub sign-in then GET /v1/me | Correct active identity; no admin/expert derived from client claims; account errors explicit |
| ENV03 | GET /v1/goals and catalog | Current goal or legitimate empty state; 503 is unavailable, not onboarding/no goal |
| ENV04 | Module capability/read-only probes | Every required login has exact role, TLS verify-full and minimal privileges; no service_role/superuser bypass |
| ENV05 | Operator migration/data reconciliation | Applied bytes/versions, RLS/grants, published/active evidence and backups recorded; no audit-time changes |
| ENV06 | Worker/config/private storage | Queues bounded/leased, cleanup scheduled, trust/key mounts separated; no network request just to make readiness green |
| ENV07 | Cross-user negative checks | L2 cannot read/mutate L1 goal/plan/session/job/item; locked user denied; logs sanitized |

A protected API 401 without a token is expected, not proof that valid auth works.
A 503 after an authenticated request must be resolved as configuration/network/database
availability; never turn it into invented empty data or a synthetic score.

## Learner full loop

| ID | Exact action / contracts | Assertions |
| --- | --- | --- |
| L01 | Authenticate, choose published career framework, POST /goals | Exact server current goal/framework ID; unsaved choice does not modify old goal; catalog failure not empty success |
| L02 | GET /goals/{id}/assessment-readiness INITIAL | Published compatible measurement config, source question/parameter/family coverage; insufficient pool blocks explicit start |
| L03 | POST /assessments INITIAL; answer by stable option IDs; pause/resume/restart | Same session identity, immutable snapshot; uncertain retry same key/body and bound; no double posterior update; no answer key/trace |
| L04 | Complete assessment, view /assessments/{id}/result and competency | Backend published results only; MET only if all required evidence/policy gates; nonempty all-MET conclusion; INSUFFICIENT remains distinct; theta/SD not percentage |
| L05 | Navigate Assessment/History/Reassessment during uncertain mutation | One verified session owner/journal; no silent INITIAL substitution, discarded uncertainty or duplicated answer/cancel |
| L06 | Learning readiness, explicit plan job, restore job, materialize DRAFT | Current goal/evidence/operation/source pins; no provider means unavailable/readiness, not fabricated plan; exact IDs/idempotency through rebuild |
| L07 | Read objectives/tasks/criteria/citations; reject or explicitly confirm | AI output remains DRAFT until learner confirms; one ACTIVE plan per goal; immutable history, no automatic replacement |
| L08 | STUDY acknowledgement | Active usable exact plan/task, prerequisites enforced; reading is not measured competency |
| L09 | Practice readiness, explicit generation/difficulty, job/review status | AI candidate DRAFT is not issued; wait/fallback only if legitimate; no automatic new item hiding a failed request |
| L10 | Task-scoped practice issue, hint, answer, feedback/explanation, report | Server scores exact option/item; key before answer forbidden; feedback only server-permitted; no assessment ability mutation; exposure recorded |
| L11 | Practice history/progress and task completion | Server counts/criteria; learner cannot submit accuracy/theta/completed_count; unassisted criteria enforced |
| L12 | REASSESS readiness with exact baseline; explicit REASSESS start | Current goal/plan/task/baseline identity, post-required-learning temporal eligibility, independent INITIAL/practice/solution family exclusions, compatible scale, reset prior |
| L13 | Complete exact REASSESS, GET comparison, complete REASSESS milestone | Eligible exact assessment ID; backend estimates/SD/evidence only; no invented improvement percent/causality/statistical significance |
| L14 | Request ADJUST, inspect draft/citations/carry, explicit confirm | Only eligible completed learning milestone; new parent-linked immutable version; server-approved compatible carry only; old active superseded atomically on confirmation |
| L15 | Goal change/history/terminal recovery | Historical results kept; exact-session reconciliation after another device completes/cancels; terminal recovery no longer shadows current navigation; never automatic assessment start |
| L16 | Stale plan due to evidence/config/source withdrawal | Learner sees reason/readiness; explicit replacement request with current eligible evidence; old history preserved, no automatic activation or invalid carry |

Live AI portions L06/L09/L14 are BLOCKED until independently authorized operational
provider/evidence/index gates and full product-use spending scope pass. Four probe calls
do not authorize an entire learner loop. If bank/scale or temporal readiness fails, record
the rejection and blocker; do not publish synthetic parameters to force a live happy path.

## Admin-only acceptance

| ID | Action | Required result |
| --- | --- | --- |
| A01 | GET /admin/console/overview | Real observed-at aggregates; unknown cost explicit, no client-derived statistics/learner traces |
| A02 | Account list/filter/pagination; lock/unlock, grant/revoke | Server authorization, CAS stale rejection, confirmation session binding, last-Admin protection and atomic audit/receipt |
| A03 | Safe import history, audit action search | Bounded metadata only; raw audit details/PII/credentials absent; actual importer is operator CLI, dry-run default |
| A04 | Generation/Embedding provider config, masked rotation/revocation, tests | Independent revisions; no secret re-read, browser direct call or fake live success; signed operator policy is read-only to Admin |
| A05 | Operation draft/history/impact/rollback | Exact CAS/If-Match/impact refs; old revocation irreversible; activation not inferred from draft or synthetic evidence |
| A06 | Derived index preview/coverage/reuse/build | Exact corpus/vector lineage/equivalence; COPY_ONLY no new provider calls; revoked proof/source blocks usability |
| A07 | Admin without Expert grant attempts review/source/report release | Denied at HTTP + guarded SQL/RLS; no client privilege shortcut |
| A08 | Console uncertain write + navigation/account/session change | Same-key/body retry, cumulative bound, confirmation invalidation; no new operation overwrites pending command |

Admin testing that creates credential/policy/test/index data or mutates roles is a
separately approved isolated scenario, not part of this preparation.

## Content Expert-only acceptance

| ID | Action | Required result |
| --- | --- | --- |
| E01 | Question list/search/filter/page/version/family editing | Existing authoring contracts; draft edit CAS; immutable approved revision; no unintended bank publication |
| E02 | Submit/review/revise/reject | Explicit independent expert rubric bound to exact revision/content; no fake approval or IRT parameter |
| E03 | Approved OPERATIONAL AI practice release | All semantic/correctness/grounding/distractor checks + active source pins; exact revision/hash; no automatic assessment eligibility |
| E04 | Learner report resolution | Exact exposed question version; terminal resolution/reason/actor/time immutable; no retroactive score mutation |
| E05 | Managed Markdown ingestion | Authorized source owner, bytes/MIME/checksum, policy/quota/upload readiness; no paid call before reservation; no database lock across I/O |
| E06 | Source activation/retirement | Ready manifest validated; ACTIVE withdrawn via accepted fence; new retrieval/finalize blocked, historical refs preserved |
| E07 | Expert attempts Admin accounts/policies/general reindex | Denied; source-ingestion permission does not imply general corpus management |
| E08 | Revocation/lock vs console report/source mutation | Isolated controlled native two-order tests; first effective fence determines result; revoked replay denied and no successful mutation audit/receipt |

No real expert scientific endorsement is manufactured by these scenario definitions.

## Recovery, safety and stop conditions

- Stop live execution for unknown usage, unexpected destination/DNS, schema/refusal/
  truncation mismatch, budget exhaustion, stale lease/policy or evidence withdrawal.
  Preserve failed jobs/audit/reservation history; do not reset counters or retry by new key.
- Pause/cancel/reconcile via existing authenticated contracts; no ability rewrites.
- Rollback must use existing reviewed deployment/config-revision guards; code rollback
  is not permission to resurrect revoked credential/provenance or restore an old DB.
- Product receipt/journal limits and history must remain visible. Do not claim memory-only
  Admin journals persist browser reloads. No replacement item/job auto-issued for errors.
- No scenario grants hosted migration, R2/VPS/CD/Funnel mutation or public data publication.

## Acceptance report template

| Case ID | Track/target/source SHA | Exact scope IDs | Expected | Observed safe code/state | Evidence hash/ref | PASS/FAIL/BLOCKED/NOT_RUN |
| --- | --- | --- | --- | --- | --- | --- |
| ENV01–E08 | OWNER TO FILL | OWNER TO FILL | As above | NOT_RUN | None yet | NOT_RUN |

Record blockers separately from defects: missing config, missing verified connection,
unpublished framework, insufficient independent bank, missing calibration/scale evidence,
unverified provider/auth/data-use, no enforceable monetary cap, absent worker scheduling,
inactive source/index, expired/revoked policy or unsupported CLI. Never soften guards
to mark a product scenario PASS.

Reuse existing offline suites as prerequisites, not real product acceptance:
test_admin_console.py, test_assessment_native.py, learning backend scenario and
client assessment/learning/practice/reassessment controllers/widgets. Gemini's visual
Stage 3 can proceed independently on fixtures; no shared UI work is owned by this PR.

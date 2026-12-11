# Learning service — Phase 9A

Backend only. Learning consumes eligible AI drafts, manages learner confirmation and tracks
learning evidence. Assessment remains the sole owner of ability/diagnosis/published results.
No numerical engine is changed.

## Contracts and lifecycle

`LearningService` owns plans/tasks and delegates practice to `PracticeService`. Explicit
server-owned `learning-v1` policy lives under the exact ACTIVE operation config's
`settings.learning_service`: acceptance/provenance, minimum qualifying answers, accuracy,
assistance policy, item lifetime, hint limit and UNSEEN_EVER. TEST policy requires explicit
test composition. AI prose never becomes a numeric completion threshold.

PLAN_DRAFT consumption revalidates owner/account/current goal, published assessment evidence,
framework/scale/targets, context hash, exact operation config/model/embedding registry,
ACTIVE source versions/chunk hashes/locators, prerequisites and structured task contract.
Historical SUCCEEDED is insufficient. Generic fallback is not materialized as personalized.
A unique index plus owner lock allows one materialization per run; a new key returns the
existing historical plan with current usability instead of making a second version.

The plan pins content/policy/context/source identity in policy_snapshot. Legacy rows retain
{} and are not backfilled or claimed usable by the managed API. Confirmed content is immutable.
Reads distinguish current usability from historical status and never persist status changes.

```mermaid
stateDiagram-v2
    [*] --> DRAFT: eligible AI run materialized
    DRAFT --> ACTIVE: learner confirms after revalidation
    DRAFT --> REJECTED: learner rejects
    ACTIVE --> COMPLETED: all tasks have evidence
    ACTIVE --> SUPERSEDED: learner confirms matching child
```

Confirmation atomically checks/locks the owner and parent, voids outstanding parent practice
while that plan is ACTIVE, supersedes it and activates the child. Existing one-active-plan
index remains. Competing confirmations serialize; stale parents fail. PLAN cannot replace an
ACTIVE plan; ADJUST explicitly pins it. Generation never activates a plan automatically.

STUDY completion is acknowledgement, not competency. PRACTICE uses actual persisted scored
answers under assistance policy. REASSESS requires a new compatible publishable reassessment
after confirmation. The server appends this milestone to the AI STUDY/PRACTICE draft.
Earlier task positions must be completed. Carry-forward requires exact parent task/skill/type/
criteria/sources/full definition and real completed evidence. Chained progress resolves from
original answered items with cycle checks. A new baseline does not carry old REASSESS completion.

## Transactions

```mermaid
sequenceDiagram
    actor Learner
    participant API
    participant Learning
    participant DB
    Learner->>API: confirm + Idempotency-Key
    API->>Learning: authenticated identity
    Learning->>DB: BEGIN; policy/source/evidence/prerequisite fences
    Learning->>DB: owner locks; receipt hash; plan row
    Learning->>DB: validate exact pinned contract
    Learning->>DB: supersede + activate + receipt + audit
    Learning->>DB: COMMIT
    Learning-->>Learner: safe PlanView
```

Commands reuse Phase-5/8 fences (247,9) policy, (247,8) source, (247,5) evidence, (247,1)
prerequisites, then existing assessment owner/goal/exposure locks and rows. No network call
occurs under locks. AI creation rebuilds/pins scoped context after preliminary checks.
Generic Phase-8 AI HTTP input remains original PLAN/GENERATE; internal ScopedJobRequest is
used only by Learning for task-scoped GENERATE and parent-scoped ADJUST.

Answer/progress/exposure/receipt/audit changes are atomic. Known expiry/withdrawal may commit
VOID and an error receipt before returning a business error. Unknown DB/audit failures roll
back. Replays do not increment counters. Nonmutating reads use REPEATABLE READ READ ONLY;
task readiness takes short locks without business writes.

ADJUST requires active parent, publishable compatible reassessment against its baseline,
current progress and valid sources. Queue/preflight/finalize/consumption retain all pins.
Output is DRAFT; confirmation/carry remain separate. Safe history/readiness/summary/report
APIs never expose raw posterior/likelihood/context, selection trace or bank keys.

## Migration and rollback

20261210141346_learning_practice_contracts.sql adds two JSON snapshots and narrow unique
indexes on existing tables, plus review/release, practice, task and baseline guards.
tn_learning reads ACTIVE config and calls evidence eligibility, not approval/calibration or
measurement writes. Content retains expert review; Assessment retains scoring/results.

Stop new requests and drain work before rollback. Preserve immutable plans/tasks/reviews/
exposures/receipts. Restore matching old function/trigger definitions with application rollback;
disable routes before removing guards. Do not drop populated snapshot columns/history as a
shortcut. A reverse migration must account for new rows and foreign keys. No Cloud apply.

See [API](learning-api.md), [practice](practice-lifecycle.md), [reassessment](reassessment.md),
[operations](worker-operations.md) and [verification](phase9a-handoff.md).

## Final-review contracts

Milestone completion now pins the exact post-learning reassessment; independent measurement
validity is separate. Stale ACTIVE plans have explicit replacement readiness/jobs, no carry
and learner-confirmed atomic replacement. Learning job replay precedes mutable status checks.
See [final review](phase9a-final-review.md) for exact temporal, recovery and legacy behavior.

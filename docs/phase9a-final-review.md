# Phase 9A final review ? temporal milestones, recovery and replay

Accepted baseline: 7dd416aacc576a9abd226b9cd21f5e9f06082584, Draft PR #7.
Scope is limited to the three review findings and regressions. No engine or architecture
rewrite, Muse change, Cloud/VPS operation or Phase 9B UI.

## 1. Learning-use eligibility is separate from measurement validity

Independent REASSESS remains available through the unchanged Assessment Service. A completed
measurement can be valid for history/comparison yet ineligible for a learning milestone.
Learning requires all mandatory STUDY/PRACTICE tasks on the exact ACTIVE plan completed with
server timestamps. Readiness time is max(plan.confirmed_at, required task completed_at).
The reassessment must have started strictly after that time, with the exact plan baseline,
compatible framework/scale/targets and currently usable published evidence.

POST tasks/{id}/complete accepts optional {assessment_id} for REASSESS only. Without it the
server selects the latest eligible completed reassessment; it never selects an early result
merely because that result predates no later candidate. STUDY/PRACTICE keep their empty-body
contract; non-REASSESS assessment_id is rejected. TaskView adds safe reassessment_id.

An immutable learning_tasks.reassessment_evidence JSON pin records contract version, exact
plan/task/baseline/assessment IDs, plan policy hash, required task IDs/completion times,
ready-after/start times and measurement hash. Direct DB completion with an early or forged
pin fails. Completed evidence/timestamps cannot be rewritten. New completion timestamps are
server-generated; a statement fence takes existing policy/source/evidence/prerequisite/owner
locks before task row locks, matching Assessment start and Learning commands.

ADJUST requires the completed milestone's exact bound assessment ID and revalidates this pin
at request/context construction, worker claim/preflight/finalize and draft consumption. It
cannot substitute another early assessment with the same baseline. Prior reset, independent
family exclusions, scale/publication/boundary guards and historical measurement rows are
unchanged. No causal/significance/percentage-improvement inference is made.

Historical milestones receive only the empty-column default; no attestation is fabricated.
A managed ACTIVE plan with an already completed but unbound historical milestone reports
learning_milestone_evidence_unbound and can use recovery. Its old task/result rows remain
unchanged. This is current-use eligibility, not retroactive erasure of a measured result.

## 2. Explicit stale ACTIVE-plan recovery

GET plans/{id}/recovery-readiness reports the current stale reason and either a usable
assessment ID or new_assessment_required. Missing current policy or scoped ACTIVE knowledge
returns an explicit policy/current_knowledge_sources_required code. Source presence checks
are metadata readiness, not a promise that semantic retrieval/generation will succeed.

POST plans/{id}/replacements with {assessment_id} creates an internal PLAN job pinned to
replaces_plan_id. It is allowed only for an owned current-goal ACTIVE plan that is stale.
Malformed snapshot/content is an error, not a reason to bypass provenance through recovery.
The job uses current eligible assessment/framework/scale/config/model/source evidence.
Old source pins and progress are not copied into provider context. Exact stale parent ID,
version, policy hash and classified reason are pinned and rechecked; no silent substitution.

Materialization creates a DRAFT child, preserving the old ACTIVE plan until learner confirms.
Recovery carries no progress, including config-only replacement; both service and DB block
carried_from_id for recovery tasks. Confirmation revalidates the draft/current pins, checks
the exact parent, voids its outstanding practice, supersedes it and activates the child in
one owner-locked transaction with receipt/audit. A competing confirmation loses without
creating two ACTIVE plans. Rejection/failure does not remove the old plan or history.
No goal change is needed. If old assessment evidence is withdrawn, a fresh eligible INITIAL
assessment can supply recovery evidence; incompatible or unpublished results remain blocked.

```mermaid
sequenceDiagram
    actor Learner
    participant Learning
    participant AI
    participant DB
    Learner->>Learning: recovery-readiness
    Learning-->>Learner: stale reason + current evidence readiness
    Learner->>Learning: replacements(assessment_id) + key
    Learning->>AI: server-owned PLAN replacement scope
    AI->>DB: pinned context/policy/source checks and ordinary queue lifecycle
    AI-->>Learner: PLAN_DRAFT when valid
    Learner->>Learning: materialize, then confirm + key
    Learning->>DB: fences + owner lock + exact parent + atomic replacement/receipt/audit
    Learning-->>Learner: ACTIVE child, no stale progress carry
```

## 3. Immutable Learning job receipts

request_plan/request_generation/request_adjustment and replacement now check the owned
ai.create receipt before mutable goal/task/plan validation. They verify the stored canonical
request hash and match original endpoint/body inputs against the immutable server request.
The original JobDTO creation response replays, even after confirmation, task completion or
parent supersession. No new job/provider call is created. Different body/kind/scope conflicts.
Current learner/account authorization and owner-scoped RLS still apply; locked/revoked users
cannot replay. No client-owned policy or raw AI request scope is introduced.

New requests follow existing validation and atomic AI creation/key serialization. This does
not wrap a separately committed AI insertion in a pretend atomic Learning receipt, change
historical receipt hashes or add a second idempotency store. The new optional internal
replaces_plan_id is excluded when absent, preserving original PLAN/GENERATE/ADJUST hashes.

## Migration and rollback

20261211013933_learning_temporal_recovery_review.sql adds one JSON column, one narrow
invoker predicate and trigger guards; no table, index, runtime login or broader table grant.
Predicate execution is restricted to tn_learning/tn_agents. Public/client/service_role and
other module capabilities cannot call it. Existing RLS and immutable plan/task guards remain.

No Cloud apply. For rollback, disable milestone completion, ADJUST and recovery writes and
drain affected queued jobs first. Preserve all new evidence/history and the column. Restore
matching prior application/function definitions only with a reviewed reverse migration;
do not drop populated evidence or re-enable the old weak milestone path as a shortcut.
Forward repair is preferred while these writes are disabled. Historical measurement API
behavior remains usable throughout because Assessment was not modified.

## Verification and evidence

Tests cover early-start and start-during-learning rejection, later correct-order success,
exact pin/timestamp immutability, historical measurement preservation, source/config/evidence
recovery, missing current sources/new assessment readiness, no carry, audit rollback, HTTP
replay/conflict and locked accounts. Native PostgreSQL uses actual independent connections
and a controlled blocked second confirmation, plus the full existing concurrency suite.

Actual final backend/native/database/Ruff results, exact HEAD/CI URLs and repeated learning
scenario manifests are supplied in the PR and separate final-review evidence ZIP. No accepted
assertion is removed or weakened. Initial test failures remain evidence: a malformed SQL
argument wrap was corrected, and the synthetic source-retirement output was fixed to cite
only current ACTIVE chunks rather than randomly choosing a retired source.

Old 138-file ZIP/source snapshots remain untouched. New scenario runs use new directories;
no full numerical research study is rerun. Live OpenAI/R2 remain NOT_RUN. Stop at Draft PR #7.

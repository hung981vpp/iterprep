# Learning API — Phase 9A

Paths relative to `/v1`. All require JWT, active role/account and ownership. POST requires
UUID Idempotency-Key: same body replays immutable response; changed body conflicts. Unknown
request fields are rejected. Responses retain no-store semantics.

| Method/path | Body/query | Safe result |
| --- | --- | --- |
| GET goals/{goal}/learning-readiness | — | ready/code/assessment ID |
| GET goals/{goal}/skill-summary | — | usable published results or unavailable reason |
| POST goals/{goal}/learning-plan-jobs | {assessment_id} | 202 JobDTO |
| POST plans | {ai_run_id} | 201 PlanView DRAFT/existing |
| GET goals/{goal}/plans | limit 1..100, UUID cursor | version/status/parent/evidence history |
| GET goals/{goal}/active-plan | — | PlanView/null |
| GET goals/{goal}/learning-progress | — | active plan; ability_updated_by_progress=false |
| GET plans/{id} | — | PlanView including usable/reason |
| POST plans/{id}/confirm | no body | atomic parent replacement/activation |
| POST plans/{id}/reject | no body | REJECTED |
| POST plans/{id}/complete | no body | COMPLETED if all tasks qualify |
| POST plans/{id}/adjustments | {assessment_id} | 202 parent-scoped ADJUST job |
| POST tasks/{id}/complete | no body | server-verified PlanView |
| GET tasks/{id}/practice-readiness | — | ready/pending/bank/policy reason |
| POST tasks/{id}/practice-generations | {difficulty: INTRODUCTORY/ STANDARD/ CHALLENGING} | 202 scoped GENERATE |
| GET practice-generations/{run} | — | owned job/review/release status, no answer |
| POST practice-items | {task_id} | 201 PracticeView |
| GET practice-items/{id} | — | safe item/current evidence validity |
| POST practice-items/{id}/answer | {option_id} | backend-scored feedback |
| POST practice-items/{id}/hint | no body | bounded grounded excerpt/assistance |
| POST practice-items/{id}/reports | {reason} | 201 owned exposure report |
| GET goals/{goal}/practice-history | limit 1..100, UUID cursor | issued/answered/void metadata |

PlanView exposes IDs/version/status/parent/baseline/run, summary/usability and ordered tasks.
TaskView has safe content/reason/criteria, source refs, actual progress and carry origin.
Progress is answered/qualifying/correct/accuracy, never measured theta. Histories use stable
UUID-desc cursors, not chronological order; version/time remain explicit.

ISSUED practice has stem/code/options/skill/expiry, feedback=null. ANSWERED feedback includes
selected/correct option, explanation/source refs, actual progress and ability_updated=false.
Already exposed historical feedback may remain after withdrawal, labeled evidence_current=false.
No practice input accepts is_correct/theta/count/skill/policy/posterior. Hints use ACTIVE source
excerpts, not fabricated generated answers. Reports do not adjudicate or edit content.

Expert-only POST admin/questions/{id}/practice-release requires expected_revision,
expected_content_hash, reason and explicit key/source/family/semantic/grounding/distractor checks,
plus relevance/clarity/distractor_quality ratings 1..4. It records immutable review, not calibration.

## Assessment additions

Original INITIAL request and Session DTO are unchanged. POST assessments additionally accepts
{goal_id, mode: REASSESS, baseline_id}; missing baseline/unknown fields are invalid. Readiness
supports `?mode=REASSESS&baseline_id=...`. Existing session/answer/next/pause/resume/cancel/finish
APIs apply. GET assessments/{id}/comparison returns same-scale before/after theta/SD/count/status,
delta and remaining gap, explicitly no statistical significance/percentage claim.
GET goals/{goal}/assessments is bounded safe history. Phase-8 generic AI job status remains.

## Errors and client states

Errors: {detail:{code}}. 401 unauthenticated; 403 locked/revoked; 404 invisible ID; 422 invalid
body/option; 409 state/evidence/policy/replay conflict; 503 unavailable/unconfigured runtime.
No DB/private-context details are returned.

| Category | Representative codes |
| --- | --- |
| Ownership | forbidden, goal_not_found, goal_not_current, plan_not_found, task_not_found, practice_item_not_found |
| Plans | personalized_draft_unavailable, learning_policy_missing_or_invalid, plan_policy_changed, plan_evidence_changed, plan_snapshot_invalid, plan_content_changed, plan_adjustment_required, plan_parent_changed, plan_not_draft, plan_not_active, plan_tasks_incomplete |
| Tasks | task_prerequisite_incomplete, task_already_completed, practice_criteria_not_met, reassessment_required, carried_progress_chain_invalid |
| Practice | practice_bank_unavailable_or_pending_review, practice_item_not_issued, practice_item_expired, practice_evidence_withdrawn, practice_hint_limit, grounded_hint_unavailable, invalid_option |
| Replay | idempotency_conflict |
| Evidence | assessment_evidence_unavailable, source_withdrawn, comparison_evidence_unavailable, comparison_scope_or_scale_mismatch, comparison_target_version_mismatch, comparison_parameter_provenance_invalid, baseline_snapshot_mismatch, adjustment_baseline_mismatch |

Reused AI/Assessment codes also apply. Flutter Phase 9B must render pending review, insufficient
independent pool, stale draft and unavailable evidence explicitly, never fabricate content,
auto-activate a plan or display feedback before accepted scoring. OpenAPI derives strict
schemas; full HTTP integration tests exercise this contract on synthetic fixtures.

## Phase 9A final-review additions

GET plans/{id}/recovery-readiness returns ready/code/reason and current assessment_id when
available. POST plans/{id}/replacements accepts {assessment_id}, requires Idempotency-Key
and returns 202 JobDTO. It creates only a DRAFT child after ordinary AI validation.
POST tasks/{id}/complete accepts optional {assessment_id} for REASSESS; empty body remains
compatible. The safe task response adds reassessment_id. ADJUST requires that exact completed
milestone pin. Same successful job key/body replays after task/plan status changes; different
body conflicts, and current account/role authorization still applies. New codes include
learning_reassessment_temporal_ineligible, learning_reassessment_milestone_required,
learning_milestone_evidence_unbound, assessment_id_requires_reassessment_task,
plan_recovery_not_required, recovery_parent_unavailable, current_knowledge_sources_required
and new_assessment_required. No source match still follows normal AI fallback, not fake content.
See [review](phase9a-final-review.md) for concurrency/provenance and compatibility.

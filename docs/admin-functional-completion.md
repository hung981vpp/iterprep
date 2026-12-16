# Phase 9B.6 — Functional Admin completion

Draft review handoff. A6.2 remains pending. No live provider, hosted migration,
VPS/R2/CD mutation, production activation or research-data change is part of this PR.

## Scope audit and coverage matrix

Audit sources: SRS v1.0 FR29 and FR35–38, BA v3.2 Admin/Expert use cases,
existing Question Authoring, RAG/index and provider-management contracts.
Current code takes precedence over older preview descriptions in architecture.md.

| Route/workflow | Before | This phase / authority | Remaining limitation |
| --- | --- | --- | --- |
| /overview | Placeholder | Real SQL aggregates: accounts/locks, assessment/question/source/job states, open reports, expired jobs, completed-job mean elapsed seconds; observed timestamp | Actual cumulative monetary cost is UNKNOWN, not inferred from reservations. No invented token prices |
| /sources | Placeholder | Expert bounded/searchable source-version metadata, checksums, license, state, legacy chunk count and derived-index IDs/states/counts; READY activation through existing RAG contract, ACTIVE retirement through accepted withdrawal fence | No arbitrary URL crawler, PDF parser or client-side embedding |
| /sources/new | Missing | Explicit managed Markdown ingestion via existing POST /knowledge/indexed-sources; operator-supplied immutable build references; server owns authorization, quota, upload and activation | Advanced build-reference JSON is intentional functional integration, pending Gemini presentation. No implicit provider/model/policy defaults. Real provider/storage acceptance NOT_RUN |
| /settings/ai/indexes | Implemented A5 | Reuse existing preview/build/coverage/reuse/validation workflow, Admin only | Operational acceptance gates remain in force |
| /questions, /questions/new, /questions/:id/edit | Implemented | Reuse list/filter/pagination/version/family/edit/source/withdrawal contracts | No bank or answer-key upload in browser |
| /reviews | Implemented | Reuse expert review queue/form, exact revision and explicit rubric | No automatic approval/calibration |
| /questions/:id/practice-release | Missing UI, existing backend | Expert-only full semantic rubric, explicit scores/reason; exact server revision/content hash and references | Only backend can release an approved OPERATIONAL AI question with active sources. Release is NOT assessment eligibility |
| /overview/imports | No UI | Admin safe import-batch metadata (name/version/hash/count/class), operator CLI instructions | Import remains operator-only CLI with dry-run/transaction/idempotency. No new web importer or private payload endpoint |
| /reports | Placeholder | Expert queue/status filter/pagination, exact question-version/exposure timestamp, IN_REVIEW/RESOLVED/REJECTED with required decision text | Resolution records an expert decision; it does not retire the item automatically, alter scores or modify old results |
| /accounts | Placeholder | Admin authenticated profile search/status filter, lock/unlock, explicit learner/expert/admin grant/revoke, confirmed mutation and state CAS | Existing accounts only; no Auth user creation, password reset, email/token listing |
| /audit | Placeholder | Admin bounded action search, immutable event metadata, actor/entity/time/outcome and allowlisted reason code | Arbitrary audit JSON is deliberately omitted; no raw AI context, private traces or credentials |
| /settings/ai | Implemented A5/A6 | Preserve provider/credential/test/policy/current-config/history/impact/rollback/readiness/index integration | No provider test or activation is executed by this change |
| /frameworks, /skills, /technologies | Implemented | Preserve existing editor/publication contracts | No new publication or threshold settings |

Admin is not implicitly Expert. An Admin without an Expert grant cannot list/resolve
reports, manage sources or release practice questions. Browser checks only hide controls;
HTTP and guarded SQL remain authoritative. No learner analytics drilldown is added.

## Additive backend API

All paths are under /v1 and require the current authenticated account. Console responses
are Cache-Control: no-store. The module chooses fixed capabilities, never a role from
the request. Omitted runtime module DSNs return 503.

GET /admin/console/{section}, where section is overview, accounts, audit, imports,
sources or reports. Paged sections return {items, next_cursor}; query: after UUID,
limit 1–100 (default 30), status (up to 40 characters), search (up to 160).
Accounts match display name/UUID, sources match title, audit matches action.
Pages use stable ascending UUID cursor order, not a chronology guarantee.
Overview is one REPEATABLE READ READ ONLY observation. It contains aggregates only.
Source metadata respects the managed-ingestion owner boundary, even for another Expert.

POST commands require an Idempotency-Key UUID and reject unknown HTTP fields:

| Path under /admin/console | Required body in addition to reason_code |
| --- | --- |
| /accounts/{id}/status | expected_status, status: ACTIVE or LOCKED |
| /accounts/{id}/role | expected_status, expected_roles, role: learner/expert/admin, grant: boolean |
| /reports/{id}/resolve | expected_status: OPEN/IN_REVIEW, status: IN_REVIEW/RESOLVED/REJECTED, resolution: 1–2000 chars |
| /sources/{id}/retire | expected_status: ACTIVE, expected_checksum: SHA-256 |

reason_code is an enum: ADMINISTRATIVE, SECURITY, USER_REQUEST, QUALITY, OUTDATED.
The functional UI uses ADMINISTRATIVE for access administration, QUALITY for report
resolution and OUTDATED for source withdrawal; confirmation names the action. No
arbitrary reason text is copied into audit/receipts. Expert report resolution text
is stored in question_reports, not audit.

Errors: 403 console_forbidden; 404 console_not_found; 409 console_conflict
(stale state or different-body key reuse), console_invariant (e.g. last active Admin);
422 console_invalid / schema validation; 503 database_unavailable.
Errors do not contain SQL exception text or request bodies. UI must reload after a
definitive CAS rejection; it must not overwrite the new server state.

Existing endpoints remain the source of truth for ingestion, activation, index lifecycle,
question authoring/review/withdrawal and practice release. No replacement APIs are created.

## SQL, atomicity and rollback

Migration: 20261216040000_admin_console.sql, local/CI only. No new tables, indexes,
logins or broad table privileges. Two explicit SECURITY DEFINER routines expose bounded
metadata and fixed commands to tn_operations/tn_content. Every call checks actual SET ROLE
capability plus active server-owned role grant; anon/authenticated/service_role/learner/
worker capabilities cannot execute these routines.

All privileged console commands take the existing identity fence (247,2) before
authorization, receipt lookup, withdrawal or row locks. Account changes hold it exclusively;
Expert source/report commands hold it shared until commit/rollback. Authorization is
rechecked after admission under the fence, including receipt replay. This preserves
guard_last_admin and identity audit triggers without serializing independent Expert
commands against each other. The lock order is identity -> per-actor/key receipt ->
source withdrawal (247,8), when applicable -> target row. Active-source immutability
and historical provenance remain.
No lock or transaction crosses provider/storage I/O. Existing RAG ingestion handles that I/O.

Each command validates bounded inputs, compares current state, writes business state,
safe before/after audit references, and an immutable minimal receipt in ONE transaction.
Same actor/key/body replays after current permission validation, before stale-state checks;
different body conflicts. Failed audit or invariant rolls back the entire transaction.
Terminal report decisions cannot be edited through this interface. Existing direct table
RLS/triggers are unchanged. No ability, review approval, calibration or parameter writes
are added.

Local rollback (operator review required): remove console router/UI wiring, then DROP
FUNCTION app_private.console_command(text,uuid,jsonb,uuid) and
app_private.console_read(text,uuid,integer,text,text). Keep audit, receipts and business
records. Never reset/restore existing schema or rewrite historical outcomes.

## Gemini Stage 2 integration points

Codex changes are confined to feature routes, feature-local console files, the question
detail action/route, backend contracts, tests and docs. Shared theme, AdminShell,
navigation styling, shared widgets and Gemini's worktree/branch are untouched.

Reuse ConsoleRepository, consoleAllowedProvider, consolePageProvider and existing
AdminPage/Paper/AdminButton/LabeledField/confirmAction components. Visual polish may
replace feature-local layouts without moving HTTP/JSON parsing into widgets. Keep role
states, observed timestamps, cost-unknown state, safe errors and exact server identities.
The advanced ingestion build form can become an operator-reference picker only against
existing approved backend reads; do not invent default permits/models.

Confirmation must be invalidated when the authenticated session/repository changes.
New console commands are single-flight across route rebuilds, retain deep-copied exact
body/key for uncertain failures and allow at most three explicit sends per in-memory
operation. A distinct operation is blocked while outcome is uncertain; definitive 4xx
(except 408/429) settles it. No hidden retry or automatic item/provider invocation.
This Admin journal is memory-only: browser reload is NOT claimed as durable mutation
recovery. At the attempt bound operators must inspect server state; full reload never
automatically resubmits a write. Server receipts remain the replay authority.

## Validation evidence and remaining limits

Actual counts are recorded in implementation-status and the PR after runs finish.
New integration tests cover role/capability denial, masked metadata, last Admin, state CAS,
same-body replay/conflict, locked actors, report exact-version resolution, source retirement/
owner scope, audit rollback and strict HTTP input. Native additions use the existing isolated
PostgreSQL fixture with real restricted logins/connections, controlled lock interleaving
and receipt/audit rollback. PGlite tests are not claimed to prove concurrency.

Admin tests cover API paths/filters, request key/body isolation, three-send bound, single
flight, confirmation/session changes, loading/empty/error/readiness, responsive shell and
practice semantic rubric. Existing A5, question/content and Phase 4–9A assertions stay.

Not claimed: operational provider compatibility, physical-device acceptance, live storage/
embedding ingestion, production dashboard performance, arbitrary PDF ingestion, Auth
administration, email delivery, deployment or production migration. Creating a successor
source in an existing source_key/version lineage is not exposed by current SourceInput;
this UI does not invent that contract. Independent new source ingestion/retirement and
derived-index revisions are supported by the existing contracts.


## Verified handoff counts

| Check | Actual local outcome |
| --- | --- |
| All non-native backend assignments (unchanged optimized CI planner) | 1169 PASS, 0 FAIL; complete non-native inventory, no duplicate selection |
| Native PostgreSQL module | 120 SKIP / NOT_RUN locally; Docker daemon unavailable; required in CI |
| New console integration subset | 9 PASS, included in 1169 |
| Database/RLS suite | 76 PASS, 0 FAIL, 0 SKIP |
| Full Admin after merged Design System integration | 108 PASS, 0 FAIL, 0 SKIP |
| Flutter analyze / Ruff check / Ruff format | PASS |
| Live providers/storage/physical devices | NOT_RUN |

The two new native tests stay in the existing dedicated PostgreSQL shard with real
restricted logins, controlled blocked-connection interleaving and audit rollback.
The independent main Design System merge was incorporated verbatim; only feature-local
console error/permission state cards were adapted to existing Paper contracts. No
Design System test assertion, shared component or theme implementation was changed.
Private fixtures, live contexts, credentials and answers from research banks are absent
from this diff. Final SHA and final-head CI status are in the Draft PR handoff.


## Final review F01 — concurrent identity withdrawal

The identity fence is the serialization boundary. If revocation/account locking commits
first, a waiting Expert command checks the new authorization and fails before business
mutation, successful command audit or receipt. If an authorized command has the shared
identity fence first, later revocation must wait until that command commits/rolls back,
even while the command waits on the source-withdrawal fence or report row. There is no
claim that revocation cancels an already-serialized command. Historical receipts remain
immutable; replay after revocation/locking is denied by current authorization. Explicit
authorized restoration permits the same original receipt without another mutation.

Eight deterministic native PostgreSQL cases cover source retirement and report
resolution, each against role revocation and account locking, in both serialization
orders. Commands use independent restricted tn_content_api/tn_operations_api connections;
three distinct backend PIDs and pg_blocking_pids prove the downstream-resource ->
authorized-command -> revocation wait graph. Negative cases check unchanged business
state and zero successful command audits/receipts; positive cases check exactly one
mutation/audit/receipt and denial/restoration of immutable replay.

The existing unmerged console migration is amended in place; no new table, grant,
runtime identity, API, UI or hosted migration is added. All locks are transaction-scoped
and confined to SQL commands; none spans network, storage or provider I/O.

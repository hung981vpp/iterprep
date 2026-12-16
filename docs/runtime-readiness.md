# Phase 9B.7 — Runtime readiness (review pending)

PR #32 preparation was merged at exact approved HEAD
243b453f01ff1d8921a61d000cbd1737159fd517 after full Checks success (run 49800228867).
Merge commit: **90583d2fec1f8fe36df65bf2b216870494420f4a**.
This focused change fixes only managed-only worker composition and supplies operator
inspection/startup instructions. Feature/UI/algorithm scope stays frozen.
Gemini Stage 3 worktree, themes, components, .vscode and optimized CI remain untouched.

## Managed-only worker

scripts/ai_worker.py now always requires the restricted Agents connection for execution,
but creates OpenAIProvider only when OPENAI_API_KEY is explicitly nonempty.
With no legacy key, AIService and ProviderResolver receive legacy=None, while the
existing ManagedAdmission is still wired into the resolver. Managed exact pins,
signed policies, encrypted credentials, call ledger, index/lease/deadline/quota/
revocation checks and source finalization remain authoritative; no bypass/fallback.
The worker does not infer a provider from hostname or ambient SDK environment.

ai-v1 jobs still need an explicitly configured legacy adapter/key. Without one,
existing per-job resolution fails with provider_resolution_unavailable; the normal
AIService error/finalization path remains responsible for terminal outcome. Unknown
policy versions, missing/wrong v2 pins or failed admission never downgrade to ai-v1,
even if a legacy key is present. No new production fake-provider flag.
A mixed queue must have legitimate per-job provider readiness; this fix does not
authorize any invocation, create policies, or make an OPERATIONAL provider eligible.

Execution still needs --allow-live-provider-cost and separately approved budget.
Scheduler still requires restricted Maintenance configuration; maintenance-only still
mutates bounded queue cleanup and is not a read-only connectivity probe.
No locks span provider/storage calls. No daemon or provider was started in this task.

## Staging inspection: concrete approval boundary

Target proposed for READ ONLY inspection: Supabase project
**yfckoueypahwxajjhqmb**, database postgres. This existing project is NOT assumed disposable.
First obtain explicit owner approval of target + the exact two SQL files:
[structure/24-version/login inventory](operations/staging-readonly-inventory.sql),
then [metadata readiness](operations/staging-readonly-readiness.sql).
The second file is allowed only if the first confirms required schema.
These files are documentation tooling, outside migrations; nothing executes them
automatically. They use BEGIN REPEATABLE READ READ ONLY, bounded statement_timeout
and ROLLBACK, with metadata/count projections only. No credential, answer, prompt,
posterior, encrypted payload, raw config JSON or learner PII projection.

Use an existing authorized inspection connection and a verified target; do not run a
CLI command that creates cli_login_postgres/another role to obtain access. Do not
grant broader runtime access just to make inspection succeed. If the connection lacks
catalog/application metadata access, report denied scope and stop for operator review.
No DSN/password on command line, in transcript, SQL file or Git. Service/auth files and
read-only TLS configuration belong to the operator, outside repository.

Example only, **NOT EXECUTED**, after explicit approval and operator-created service:
    
    psql "service=iterprep-staging-inspection sslmode=verify-full" -X -v ON_ERROR_STOP=1 -f docs/operations/staging-readonly-inventory.sql
    # Only after structure/prerequisites are confirmed:
    psql "service=iterprep-staging-inspection sslmode=verify-full" -X -v ON_ERROR_STOP=1 -f docs/operations/staging-readonly-readiness.sql

Verify service hostname/project out of band, bundled/approved CA, exact database and
existing identity before execution. Commands do not configure a service or copy secrets
from tmp/staging.env. ON_ERROR_STOP plus process disconnect rolls back any unfinished
read-only transaction. Do not paste unsanitized driver errors if they contain DSNs.

### Reconciliation decisions and present unknowns

1. Compare all 24 source version IDs against schema_migrations; report MISSING_REMOTE
   and UNEXPECTED_REMOTE explicitly. Recorded version is not proof of matching applied
   SQL bytes; compare approved deployment archives/function definitions separately.
   In particular console F01 was amended before merge. If older bytes were applied to
   a real target, STOP and prepare a forward migration for separate review.
2. Verify required tables/extensions/RLS/triggers/guarded functions and allowed EXECUTE.
   Inventory grants can be incomplete under the inspector's permissions; report that.
   Server eligibility/publication, not a count query, decides operational readiness.
3. Classify each of ten expected dedicated identities as ABSENT, NOLOGIN, LOGIN_UNVERIFIED
   or VERIFIED (only after a separately authorized restricted connection probe).
   Check exact membership, NOINHERIT, no superuser/BYPASSRLS/CREATE privileges, expiry,
   TLS and capability. Check cli_login_postgres expiry only; never delete/rotate it.
4. Current Cloud state is UNKNOWN/NOT_INSPECTED: do not label a login existing or missing
   based solely on a local .env or committed CREATE ROLE. The three original staged
   DSNs were previously shape-checked, not executed; never print or copy that file.
5. Inspect only framework/config status+version/scale-link metadata and question counts
   by scope/review/validation/retirement. Count appropriate parameters/independent families
   by skill/level/technology/scale. These are shape checks, not full eligibility.
6. Published framework+explicit versioned scale linkage, complete EAP/boundary policy,
   approved/VALID OPERATIONAL questions, calibrated AI parameters, exposure exclusions
   and feasible per-skill coverage must pass authenticated readiness APIs afterward.
   Muse RESEARCH/UNREVIEWED/unparameterized content cannot be activated to fill a gap.
7. ACTIVE AI config/provider/index/source counts are not live acceptance. Check exact
   provenance via existing guarded APIs, without extracting secrets/config JSON.

### Backups before any later mutation

Operator must establish whether real Auth/app data require preservation; assume yes until
confirmed. Record hosted backup/PITR availability/retention, encrypted export scope covering
application schemas/data, Auth accounts and role/grant definitions (no password hashes),
private storage object references, receipt/audit/history and authorized offsite custody.
Verify an isolated restore rehearsal with no reset/restore into this current project.
Actual backup/export copies sensitive data and needs its own approved scope; none was run.
Do not treat a successful schema dump as a full data/Auth/storage backup.
Provisioning, password rotation, grants, migrations, data publication and deployment are
separate mutation approvals with exact plan/diff/rollback. No automatic repair.

## Per-process exact configuration

Each DSN uses the matching dedicated login and sslmode=verify-full. The runtime validates
the capability; a public Supabase key/service_role is not a PostgreSQL password.

| Process | Fields to supply for selected capabilities | Never required here |
| --- | --- | --- |
| Minimal web API for real Auth, /me, /goals, catalog | SUPABASE_URL, DATABASE_URL (tn_identity_api), LEARNING_DATABASE_URL (tn_learning_api), CORS_ORIGINS for actual Admin origin | AI keys, worker/operator DSNs, R2 |
| Web API content/assessment/learning/AI management additions | CONTENT_DATABASE_URL (tn_content_api), ASSESSMENT_DATABASE_URL (tn_assessment_api), AGENTS_DATABASE_URL (tn_agents_api), RAG_DATABASE_URL (tn_rag_api), OPERATIONS_DATABASE_URL (tn_operations_api), only as needed | MAINTENANCE_DATABASE_URL, PROVIDER_WORKER_DATABASE_URL, operator DSN |
| Web managed AI/RAG composition | AI_CONFIGURATION_ENVIRONMENT, AI_KEYRING_DIRECTORY, AI_POLICY_TRUST_DIRECTORY; private R2 fields for ingestion; exact approved DB policy/config/index refs | OPENAI_API_KEY for managed-only operation |
| Learner AI worker owner mode | AGENTS_DATABASE_URL; exact environment and key/trust mounts for managed jobs; explicit allow-live flag + authorization | Legacy key for ai-v2 |
| Learner scheduler / maintenance | Above execution fields plus MAINTENANCE_DATABASE_URL (tn_ai_maintenance_api); maintenance-only needs this DSN but no provider key | Provider-worker/operator DB identity |
| Provider-test worker / derived index worker | PROVIDER_WORKER_DATABASE_URL (tn_provider_admin_worker_api), AI_CONFIGURATION_ENVIRONMENT, AI_KEYRING_DIRECTORY, AI_POLICY_TRUST_DIRECTORY; explicit execution flag/approved permits; index work adds private R2 | Legacy OPENAI_API_KEY, shared service_role |
| Operator signed-policy commands | AI_POLICY_OPERATOR_DATABASE_URL (tn_ai_policy_operator_api), exact environment/public trust/private operator signing setup as documented | This identity on web/browser/general worker |
| Legacy ai-v1 execution, if deliberately retained | Explicit OPENAI_API_KEY + accepted ai-v1 config/registry, restricted DSN and permitted budget | Reusing it as managed credential or embedding provider default |
| Flutter clients | API_BASE_URL, SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY; Mobile GOOGLE_IOS_CLIENT_ID, GOOGLE_WEB_CLIENT_ID | Any DSN, provider/R2/service_role secret |

Private R2 fields: R2_ENDPOINT, R2_BUCKET, R2_ACCESS_KEY, R2_SECRET_KEY with scoped
private-business bucket permissions. Public iterprep-assets remains UI assets only.
Keyring and trust mounts stay separate, destination-bound encrypted revisions immutable.
No file is copied or configured by these instructions.

## Reproducible development sequence (prepare, not executed live)

1. Select the main workspace and approved configuration destination. Preserve Gemini's
   worktree. Operator injects ONLY legitimate reviewed values into intended process/env;
   no automatic copying from tmp/staging.env. Settings reads .env relative to cwd.
2. Install locked dependencies in backend/.venv using the repository lock and approved
   package source. Do not upgrade SDKs or add optional module secrets to make startup green.
3. Start with Auth + Identity + Learning configuration. From repository root:
    
       powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-backend.ps1 -Port 8000

   The existing script selects backend cwd and JWKS preflight. It intentionally refuses
   missing/unreachable Auth. For liveness-only diagnostics, run uvicorn from backend with
   the explicit knowledge that protected routes remain unavailable; not a real success.
4. Verify /health and /docs, then actual JWT issuer/audience and /v1/me with an active
   real account; GET /v1/goals and /v1/catalog/roles using that same authenticated session.
   Keep Bearer in memory/secure client, never URL/transcript. Record safe HTTP/code only.
   401 is session failure; 403 locked/role denial; 503 auth_unavailable or
   database_unavailable is availability, not an empty goal list.
5. On emulator use existing adb reverse tcp:8000 tcp:8000 and localhost API origin; confirm
   intended host listener. Physical devices need an authorized reachable API origin.
   Admin origin must match CORS; public client keys do not configure backend database.
6. Independently configure/probe Content, Assessment, Operations, then Agents/RAG as
   each capability is approved. Dedicated connections should use BEGIN READ ONLY,
   exact ModuleDatabase login/role checks, SELECT ... LIMIT 0 and ROLLBACK.
   Existing deploy/runtime/check_modules.py covers only the first three DB modules.
   Do not broaden that probe's authority or claim it validates all nine connections.
7. Read existing Admin routes with expert/admin accounts; no writes required for initial
   authorization checks. Read goal assessment/learning readiness to distinguish unavailable
   infrastructure from legitimate unpublished/coverage/provider blockers.
8. Worker execution/scheduler startup and any AI call remain a separate explicit approval.
   Maintenance also mutates jobs. No worker auto-starts with the API. Verify lease/recovery/
   cleanup using offline fixtures until approved.

The API still starts without optional modules or AI credentials: /health 200, protected
routes deny unavailable capability. Do not make all DSNs mandatory. This phase does
not claim real authentication, catalog restoration, live DB access, private storage,
provider verification or complete end-to-end operation; exact configuration and Cloud
inspection are still operator prerequisites.


## Actual validation / operator actions still blocked

Merged-main Checks run 49801537620 completed successfully at the merge commit.
Local baseline Auth/resolver tests: 87 PASS before changes. New CLI/API tests: 12 PASS;
combined targeted Auth/resolver/CLI: 99 PASS / 0 FAIL / 0 SKIP. Isolated read-only SQL scripts: 2 PASS; existing provider activation/worker-ingestion
regressions: 25 PASS, including legitimate guarded managed TEST execution without a
legacy adapter. These and the 99 targeted tests total 126 distinct PASS, no FAIL/SKIP.
Full PR CI status is recorded separately in the handoff. Ruff check/format and local links PASS.
No new native concurrency mechanism or migration is introduced; existing native
regressions remain in full CI.

Fresh main-workspace field-presence audit still finds SUPABASE_URL, all nine runtime
DSNs, private R2, key/trust mounts and explicit AI environment unset. No staging.env
content was read/copied in this runtime task. Real Auth, /me and /goals cannot be
verified until the operator authorizes/provides legitimate configuration to the selected
process. No existing/missing Cloud login list is fabricated: run the approved inspection
first, then separately approve any mutations. No hosted query, provider execution,
worker launch, password operation, R2/VPS/CD/Funnel change or UI work was performed.

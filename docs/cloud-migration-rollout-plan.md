# Cloud Migration Rollout Plan — NOT AUTHORIZED TO APPLY

Target: Supabase **yfckoueypahwxajjhqmb**, database **postgres**.
Approved source baseline: main **0f24c8a88471868a08586dfd606ff0b9335f3651**.
Planning branch contains no business/migration changes. Gemini Stage 3, shared UI,
.vscode, CI and hosted resources remain untouched. No migration, real-data backup,
login provision/password rotation, provider call or VPS/R2/CD/Funnel action was run.

## Evidence and current decision

Operator's Dashboard READ ONLY inventory reports: PostgreSQL 17.12, read_only=on;
18/24 migration versions recorded, exactly six missing below, no unexpected versions.
Three dedicated logins are LOGIN; four are NOLOGIN; three absent as tabulated below.
Existing seven have appropriate capability memberships and no elevated attributes.
16/25 inspected tables exist and all 16 have RLS. Nine missing inspected tables match
pending provider/runtime/index features. pgcrypto 1.3, vector 0.8.2. Listed triggers
enabled. Legacy policies/grants were listed, but predicates/column grants not certified.
cli_login_postgres expired; preserve unchanged. Readiness was correctly not run.

This is operator-reported evidence, not an independent current Cloud query. It does not
prove absence of all pending objects: the old inventory omitted three new auxiliary
tables and six internal/capability roles. Partial/manual DDL and function/column/index
collisions still need supplemental catalog evidence. Overall status **NO-GO pending
preflight, backup/recovery and actual runtime compatibility evidence**.

## Priority 0 — restore development basics without Cloud migration

Auth + Identity + Learning can work on the existing 18-migration baseline. Do this
before upgrading Cloud: it isolates configuration/connectivity from schema rollout.
Missing newer Admin/provider routes should remain unavailable, not block basic startup.

Operator chooses the existing legitimate configuration and approves loading it into
the local process. Do not print/copy tmp/staging.env, rotate its credentials, or modify
Gemini's worktree. With operator authorization, an env-file can be loaded directly by
the process, without writing those values into another .env:

    # Proposal only — not executed here; run from the main workspace.
    Set-Location E:/DATN/InterPrep/backend
    .venv/Scripts/python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --env-file ../tmp/staging.env

The file's previously approved allowlist contains SUPABASE_URL and the three original
DSNs; current value validity/permission still needs verification. Do not infer a valid
connection from its presence. Alternative: operator injects legitimate Auth/Identity/
Learning values securely and uses scripts/debug-backend.ps1 (which chooses backend cwd
and checks JWKS). That script does not read staging.env by itself.

Verify in order: intended local listener -> /health -> public project JWKS -> real OAuth
session /v1/me -> /v1/goals -> /v1/catalog/roles. Never expose Bearer or profile/DSN values
in evidence; return only HTTP/code and scope references. Emulator uses the existing
adb reverse mapping; do not alter Gemini/device state in this planning task.
A 200 health is not DB readiness. No token -> 401; missing Auth/DSN -> fail-closed 503;
empty goal collection must be distinguished from either. Optional modules/AI keys stay
optional. Auth/Identity/Learning restoration is **NOT_RUN** here under plan-only scope.
Any runtime configuration load and actual network verification should be separately
confirmed; no role/schema mutation is needed just to test the three existing logins.

## Exact six-file release artifact

[Machine-readable manifest](cloud-migration-rollout-manifest.json) pins exact Git blob
bytes (LF) from the baseline. Windows checkout CRLF hashes differ. Export from that
commit without newline transformation, then hash the actual release bytes. Never alter
SQL, timestamps or line endings after artifact approval. Existing 18 applied versions
are not replayed; version equality alone does not prove their historical bytes match.

| Order | Version / file | Git bytes | SHA-256 (Git/LF) |
| --- | --- | --- | --- |
| 1 | [20261211142752](../supabase/migrations/20261211142752_ai_provider_configuration.sql) | 45913 | 6a40aed0993d02f9bdc2a05fcef7d90d9e2f2288e34f9c7dbb91150c74f2775d |
| 2 | [20261215021153](../supabase/migrations/20261215021153_ai_provider_review_guards.sql) | 45132 | 1ecd9b9eaed88bf4095911399399d233daf15b78f0eec560a95658867b5e55ea |
| 3 | [20261215041037](../supabase/migrations/20261215041037_ai_provider_runtime.sql) | 48098 | 2ad22fae5fb1d29977e0b88d5390ed682b92e7e02b7e215ef4ebdeafcc5e3a6b |
| 4 | [20261215053458](../supabase/migrations/20261215053458_rag_derived_indexes.sql) | 159927 | ea525c3f7844bdd3ac0e5449cd8ede64f645d0af24c1adaae55feaff3fdd2d90 |
| 5 | [20261215101000](../supabase/migrations/20261215101000_ai_verification_activation.sql) | 70768 | 6912d40a9a1b81e1c5c1f56e64571992bd1389e9baa8c4fffd3b0178e3b73c29 |
| 6 | [20261216040000](../supabase/migrations/20261216040000_admin_console.sql) | 13451 | 1bc1e30c96fd2559078aede278d7a164e0eab907d97066c286d5a11f526a4283 |

Do not use a moving main checkout at execution time. The rollout review must approve the
manifest/source commit and reconfirm all six hashes and remote history immediately
before the migration window.

## Dependency and compatibility review

| Migration | Prerequisite / effects | Data, collision and lock considerations |
| --- | --- | --- |
| 20261211142752 A2 | All prior 18; profiles/roles, receipts, audit, operation_configs, embedding_models, AI/plan tables; creates config/registry/operator roles, operations/operator API NOLOGIN roles; six provider/policy/job tables | Nullable receipt integrity key and operation provider refs; seeds ONLY reserved _catalog observation row, no credentials/policies/provider verification. Unique audit replay index scans existing metadata. CREATE ROLE/TABLE/functions/indexes must not collide; ownership-transfer authority required |
| 20261215021153 A2 review | Exact A2 objects/constraints; nullable source-config lineage, permit/deadline/audit/rollback guards | Dynamically replaces only schema_version checks; preserves legacy signed history, does not backfill permit scopes. Confirm actual check definitions first. No production permits invented |
| 20261215041037 A3 | A2/review names and constraints; creates runtime owner, provider-worker capability and API NOLOGIN role; call ledger and execution pins | Nullable legacy ai_runs pins, no backfill; alters admin-job constraints. Named drops must match exactly. Legacy null-pin rows remain; v2 insertion remains guarded |
| 20261215053458 A4 | A3 ledger/jobs; existing source/chunk/model/media and persist_ai_candidate(uuid) | Creates four derived-space/index/lineage tables and index owner; extends job/ledger/config/run columns. Adds restrictive owner policy for managed sources. Renames sink to persist_ai_candidate_legacy then wraps original signature; no bulk reembedding or legacy-vector replacement |
| 20261215101000 A6.1 | Exact A4 functions/roles/schema | Adds immutable verification proofs; renames/wraps rag_config, rag_provider/history, rag_guards, rag_original_lineage; operational activation remains evidence-gated, no LIVE evidence or approval inserted |
| 20261216040000 Admin | Existing module roles/legacy tables and A2/A4 structures for projections | Two bounded console functions with no new table/login. F01 identity shared/exclusive fence, source withdrawal and atomic receipt/audit. No direct public/client EXECUTE; no score/content mutation at migration time |

All six files declare BEGIN/COMMIT. DDL locks and constraint/index validation may block
old writers; do not call this a zero-downtime rollout. No all-six atomicity claim.
Do not assume migration-history recording is atomic with every explicit COMMIT inside
a file/runner; verify that behavior in a separately approved isolated rehearsal.
On any failure, stop and reconcile objects + history before a retry.

### Required read-only collision preflight (prepared, not executed)

Run existing 12-block inventory again near the window, then
[the supplemental metadata-only preflight](operations/cloud-rollout-preflight.sql).
It names every pending role/table and function-name collision, nullable-column targets,
baseline constraints, sink existence, audit replay duplicates and active queues.
Each uses READ ONLY/timeout/ROLLBACK. No function body, credential, raw config, question,
answer or personal data is projected. Existing-owner/ACL/definition hashes are metadata;
do not publish those outputs if your operator policy treats them as internal.

Expected 12 pending tables: six A2, one A3, four A4, one A6.1. The nine missing old
inventory tables are not the whole set: ai_operator_policy_heads,
embedding_space_equivalences and rag_index_sources also require absence/drift checks.

Preflight must additionally compare relevant policy predicates and column-level grants,
function owners/SECURITY DEFINER/search_path, baseline constraint names, indexes and
rename targets against reviewed source/prior deployment artifacts. Do not certify
predicate safety from RLS=true or compare only table-level grants. Capture hashes or
sanitized catalog projections, not private rows. Catalog name collision is a STOP
until classified as an intentional CREATE OR REPLACE versus unexpected partial DDL.
Do not add IF NOT EXISTS, drop a foreign object or repair history to suppress the error.

Migration operator must have legitimate CREATE ROLE/ownership-transfer/grant authority.
Supabase postgres is not assumed equivalent to a test superuser. Existing clean CI
success does not establish these managed-host ownership privileges. Verify the
authority before mutation and target-owner SET/ownership constraints at checkpoints;
do not grant superuser/BYPASSRLS or broader runtime roles to get past it.

## Runtime VPS compatibility gate

Operator has supplied the current image identity: source
**c09bb7e4609b03d8a1ef2548515ea0ba39ff66e5**, private image digest
**sha256:d6f973b7fb908f5090edd6c5605e767c752525955986d151b311ac8624a34583**.
One healthy API container; no AI/provider worker process or IterPrep worker/maintenance
timer observed. These are operator observations, not new VPS access. Environment,
credentials and actual configured modules remain uninspected.

[Exact-source compatibility assessment](vps-c09bb7e-compatibility.md) replaces the earlier
historical 857a8c6 comparison. All 18 migration blobs in this deployed revision are
byte-identical to the approved source baseline; six additions are the complete delta.
Old explicit-column writes, NULL execution pins, legacy vector retrieval and the preserved
candidate-sink signature support **conditional static backward compatibility** after
successful commits. No image pull, restart, deployment or actual compatibility rehearsal
was performed. Do not activate ai-v2 or create managed content/configuration for old code.

Keeping the existing API container running is different from keeping all endpoints
available: DDL can block reads/writes and exceed its five-second statement timeout.
Recommend an approved maintenance window with writes drained, queue state checked and
separate readiness probes. Missing workers reduce concurrent job execution, but do not
prove no queued jobs or synchronous RAG/provider requests. Health is process liveness only.

Before GO: separately authorized isolated rehearsal using this exact image/source,
representative sanitized legacy data and restricted identities, testing all six committed
prefixes, real Auth/goals/content/plan reads, immutable receipt replay, sink grants and
failure recovery. If compatibility fails, stop rollout; do not widen privileges or
silently change runtime/policy. Current config validity and Cloud catalog/security drift
remain gates. No new image deployment is authorized here.

## Backup and recovery gate — before any mutation

Owner/operator must approve target, copy/data scope, encrypted storage, custody, retention,
RPO/RTO and restore-test target. Check Dashboard backup/PITR entitlement and latest
successful recoverable point; do not assume a free project has managed backup coverage.
No backup containing real data was made in this task.

Required coverage:
- Schema, custom functions/triggers/constraints/indexes, table and column grants/RLS,
  custom role attributes/membership, migration registry and approved source manifest.
- Application + Auth accounts/session data where permitted; immutable receipts/audit,
  learner/goals/assessment/learning histories and source/media metadata. Schema-only
  export is insufficient; CLI filters must be reviewed to ensure app_private, auth,
  public and supabase_migrations are covered as intended.
- Existing three runtime credentials remain in operator secret custody, not dumps,
  logs or this repo. Managed daily backups do not preserve custom-role passwords.
  A roles export with no passwords preserves structure, not login usability; password
  reestablishment after disaster restore is a separately approved recovery operation,
  not an automatic rotation.
- Database backup does not include external R2 objects. Preserve object/version mapping
  and retention; no R2 mutation/download is authorized here.
- Encrypted backup artifact checksum, access check, inventory of exclusions and isolated
  restore rehearsal must be signed off before GO. Never restore/reset the current
  project to test the backup or expose real data in a public/dev environment.

Recovery decisions:
1. Failure before a file COMMIT: roll back its transaction; verify both catalog/history.
2. Earlier files committed: stop on the actual schema/history prefix. Do not rerun
   CREATE ROLE/TABLE blindly, delete registry rows or mark all six applied.
3. If legacy runtime remains compatible, keep additive schema and old runtime while
   preparing a reviewed forward fix. No destructive hand-written down migration.
4. If required, operator invokes approved PITR/restore plan with known RPO/downtime,
   secret custody and exact target. Loss of post-backup writes must be evaluated.
   This is a new mutation approval, not authorization embedded in this document.

## Official application / history procedure (proposal only)

Use pinned installed Supabase CLI **2.109.1**: only --version/--help were executed.
Its db push help supports --linked, --dry-run, --include-all, --include-roles,
--include-seed and --db-url. Current online docs also describe newer CLI --remote;
do not mix flags or upgrade CLI silently. Freeze tool version in execution approval.

Recommended route after all gates: one operator, approved exact artifact/project and
legitimate migration authentication, standard **db push** so migration execution and
schema_migrations tracking stay under the supported runner. Do not paste six DDL files
into remote Dashboard and then mark history manually. Dashboard remains read-only
inspection for this task. No db reset, migration repair/squash, db pull-generated rewrite,
--include-all, --include-seed, --include-roles or automatic --yes.

Proposed command shapes, NOT RUN:

    powershell -NoProfile -File scripts/supabase.ps1 db push --linked --dry-run
    # Only after reviewing exact pending six, explicit mutation/backup/window approval:
    powershell -NoProfile -File scripts/supabase.ps1 db push --linked

These templates are not ready-to-run instructions: operator must verify CLI connection/
TLS behavior and supply existing authorized migration authentication via secure mechanism,
not a password/DSN in argv/chat. Do not allow automatic temporary CLI role creation,
reset cli_login_postgres, or use runtime login credentials for schema ownership. A CLI
dry-run can still require an auth path/metadata setup; it was NOT assumed to be a pure
read-only inspection and was not run. If CLI cannot use existing authorized connection
without forbidden side effects, STOP and approve a supported alternative separately.

The dry-run must list exactly the six manifest versions, no extras/replay/seeds/roles file.
CLI cannot be assumed to support applying one remote version at a time; its help here
does not expose a per-version remote stop flag. All six may be one ordered batch with
per-file evidence checkpoints and stop-on-first-error; failure requires reconciliation.
Never edit approved pending files or insert/delete migration history to force alignment.
If an object was already applied out of band, first prove exact equivalence and obtain
a separately reviewed repair decision, not an automatic repair command.

## Dedicated login provisioning — separate from migrations

| Login | Operator inventory now | Plan |
| --- | --- | --- |
| tn_identity_api | LOGIN | Preserve credential/limits; verify connection, no rotation |
| tn_learning_api | LOGIN | Preserve credential/limits; verify connection |
| tn_content_api | LOGIN | Preserve credential/limits; verify connection |
| tn_assessment_api | NOLOGIN | Later approve enable/provision with its own password |
| tn_agents_api | NOLOGIN | Later approve only when needed; no provider execution implied |
| tn_rag_api | NOLOGIN | Later approve independently |
| tn_ai_maintenance_api | NOLOGIN | Later approve bounded maintenance process |
| tn_operations_api | ABSENT | A2 creates NOLOGIN; never manually duplicate |
| tn_ai_policy_operator_api | ABSENT | A2 creates NOLOGIN; operator process only |
| tn_provider_admin_worker_api | ABSENT | A3 creates NOLOGIN; worker process only |

Internal owner roles stay NOLOGIN; never make them runtime identities.
After migration verification, provision only approved process needs. Generate a unique
high-entropy password per newly enabled login in approved secret management; no shared
password, stdout, argv or SQL script file in Git. Preserve NOSUPERUSER/NOBYPASSRLS/
NOCREATEDB/NOCREATEROLE/NOINHERIT, exactly one capability membership with SET=true,
INHERIT=false, ADMIN=false. Connection limit/statement/idle transaction timeout follow
existing reviewed module convention, chosen within pooled connection budget. Configure
TLS verify-full + approved CA, validate actual login/capability and read-only permissions.

No executable provisioning script is added. Existing provision_identity_db.py only
supports the original three and may acquire CLI access; do NOT invoke it to provision
the new seven or re-provision a LOGIN role. No password changes to any existing role
are authorized. Operator DB identity never goes in API/worker config; runtime
service_role/superuser use is forbidden. cli_login_postgres remains expired and unchanged.

## Post-migration verification / release gate

Prepared supplemental [postflight metadata SQL](operations/cloud-rollout-postflight.sql)
is READ ONLY and not yet executed. Predicate fingerprints identify change; comparison
against approved expected definitions is still required and is not a predicate audit by itself.


1. Re-run source-byte verification and history: 24 RECORDED_REMOTE, zero missing/
   unexpected, approved prefixes exactly once. No equivalence assumed from history alone.
2. Existing inventory plus all 12 new tables, all created owner/capability roles, nullable
   columns/FKs/constraints/indexes, enabled triggers, intended function rename wrappers.
3. Recheck RLS and exact table/column/function grants, PUBLIC/anon/authenticated/service_role
   denial, Admin/Expert separation and restricted login membership. Verify SECURITY
   DEFINER owner/search_path and intended helper capability, not broad EXECUTE.
4. Compare baseline Auth user counts, business row counts/statuses/history and invariants
   through approved aggregate evidence, without data export or key reading. No policy
   registration/provider verification/framework publication should appear from migration.
5. Only after schema evidence is complete: run the already reviewed readiness SQL.
   It may return no PUBLISHED framework/config, no eligible operational bank, no active
   source/provider/index; these are legitimate business blockers, not reasons to seed fakes.
6. Test actual first-three runtime connections and Auth -> /me -> /goals/catalog.
   New modules remain fail-closed until separately provisioned; read-only metadata does
   not prove an API login or a real user flow. Keep AI execution/activation disabled.
7. Rehearsal/native/RLS/test results, source/image/DB refs, sanitized logs and operator
   acceptance form complete the release gate. A later VPS rollout needs its own approval.

## Ordered remediation / approvals

P0: authorize local process configuration/connection verification using the existing
three credentials, without copying/rotating them. P1: supplemental READ ONLY collisions,
predicate/column-grant checks; VPS identity evidence is now supplied. P2: backup + isolated
restore/compatibility rehearsal approval. P3: exact six-file migration/TLS/runner/window
approval. P4: postflight schema/history/security checks. P5: selective unique-password
NOLOGIN provisioning approval. P6: module/process readiness then independent content/
measurement/A6.2 acceptance approvals. None of P1 hosted execution or P2–P6 mutations
has been performed by this planning branch.

References checked during planning:
- [Supabase database migration workflow](https://supabase.com/docs/guides/deployment/database-migrations)
- [Supabase backup/restore](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore)
- [Supabase backups: password/object limitations](https://supabase.com/docs/guides/platform/backups)

Online docs are guidance; local pinned CLI help and reviewed source determine this plan.


## Read-only VPS evidence collection (operator proposal, NOT RUN)

Use existing authorized operator access only. No SSH/CI credentials are configured here.
These commands inspect metadata, not .Config.Env or resolved Compose configuration:

    cd ~/apps/iterprep-runtime
    container_id=$(sudo docker compose ps -q iterprep-api)
    test -n "$container_id" || exit 1
    sudo docker inspect --format '{{.Config.Image}} {{.Image}} {{.State.Health.Status}}' "$container_id"
    image_id=$(sudo docker inspect --format '{{.Image}}' "$container_id")
    sudo docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$image_id"

If labels are empty, map immutable digest to the reviewed GHCR publication receipt;
do not guess source from service version 0.1.0. Report API vs worker processes as
presence/count only. Do not send passwords, keys, tokens or entire inspect/config output.
Operator has now supplied the identity/process observations above; repeat only if the
runtime changes. Configuration, queue and exact-image rehearsal evidence remain missing.

## Original planning validation (historical, before authorized rehearsal)

Six source hashes, byte lengths, order and BEGIN/COMMIT envelopes matched the pinned
Git baseline. Both supplemental SQL files passed lexical READ ONLY/timeout/ROLLBACK
checks; no semantic DB execution or permission validation is claimed. 67 local document
references resolved. Ruff check/format passed for 207 unchanged source/test/script files.
No full business test rerun or migration rehearsal was performed for a plan-only change.


## Authorized supplemental completion and local rehearsal

See [Dashboard block guide](cloud-rollout-dashboard-guide.md) for 13 independent READ
ONLY preflight blocks, 12 postflight blocks, expected counts and per-block STOP rules.
Automatic inventory now includes 80 created/renamed function names, all six A4/A6.1
rename targets and 71 explicit / 90 final new indexes including constraint indexes.
The source-derived catalog compares exact identities, owners, SECURITY DEFINER,
search_path, ACLs, column grants, policy/default/constraint/index/trigger fingerprints.
Only metadata and counts are returned; no private row content or executable business
functions are selected. Six approved migration files and their hashes remain unchanged.

Authorized synthetic PostgreSQL17.12/pgvector0.8.2 rehearsal using c09bb7e source passed
all seven committed states, legacy projections/replay/sink/restricted grants, six fault
rollbacks and explicit schema/history gap detection. All 25 Dashboard blocks executed
READ ONLY in the isolated environment. A3 DDL reproduced the old five-second read
timeout; process liveness is insufficient. [Sanitized evidence](operations/cloud-rollout-rehearsal-report.json).
Exact-image, hosted TLS/Auth, actual Supabase CLI history-runner atomicity, backup and
Cloud catalog validation remain unverified. No Cloud execution or migration is approved
by these local results or by merging this PR. No provider request or hosted mutation ran.

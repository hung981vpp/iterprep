# Phase 9B.7 — Product Acceptance readiness

Audit date: 2026-12-16. Feature scope frozen. This is preparation, not production
acceptance, deployment authorization or a claim that the real system is fully usable.
Gemini/Antigravity owns Stage 3 Admin presentation in its separate worktree.

## Verified merge and evidence boundaries

PR #30 approved HEAD f40e28fbca1af3e6e492d9492d4c9086615e99ac was marked ready and
merged as **7763e19bfcc8e27bfeb53fabe7853c743cf5eaec**. Its parents are approved
main 2c67b714948ceafea9549f5cbd533784d8f99e4b and that exact PR HEAD.
Checks run 49772455723 succeeded 16/16; tested PR merge
56d07436217b5c02219ac4202f2cc9e7f73e722a has the same approved parents.
Local main was fast-forwarded; this documentation branch starts from the new main.
Main Checks run 49798652819 completed successfully: 15 jobs SUCCESS and the
backend-image job SKIPPED under workflow semantics. No merge of this documentation PR is implied.

| Observation | Actual evidence / limit |
| --- | --- |
| Main workspace backend/.env | Only APP_NAME, CORS_ORIGINS and AI_CONFIGURATION_ENVIRONMENT have values; the AI environment is still unconfigured |
| Ignored tmp/staging.env | Allowlist only: APP_NAME, CORS_ORIGINS, SUPABASE_URL and three identity/learning/content DSNs; project hints and dedicated login names match, all three specify verify-full |
| Staging DSNs | Presence/shape verified, not connected; no password, URL or secret is printed/copied |
| Local port 8000 | No listener observed; bounded loopback requests could not connect. No backend was started/restarted |
| Historical emulator 503 | Owner reports Anti/Gemini Stage 1/2 on emulator-5554, adb reverse tcp:8000 tcp:8000, default localhost:8000/v1, GET /v1/goals; that worktree lacked Supabase/Identity/Learning settings. That worktree was not inspected or changed here |
| Offline reproduction | Real app with empty configuration: /health 200; /v1/goals without Bearer 401 invalid_access_token; with an isolated synthetic verified-identity dependency, /v1/goals, /v1/me and Admin overview 503 database_unavailable. This is not real authentication or Cloud connectivity evidence |
| Cloud schema, role provisioning and active data | NOT_QUERIED this phase. Local files, previous CLI links or historical reports cannot prove current hosted migration/policy/role state |
| VPS | Operator previously reported healthy runtime; NOT_INSPECTED now. Health/three modules alone do not validate all newer functionality |
| Live provider, private R2, DNS/TLS transport | NOT_RUN; endpoint selection and synthetic CI are not live approval |
| CI and development dependencies | Accepted CI tests prove isolated behavior. Installed FastAPI 0.165.2, psycopg 3.3.9, LangGraph 1.3.1, OpenAI 3.66.0, HTTPcore 1.0.9, Pydantic 2.14.4 observed locally; use backend/requirements-ai.lock, not ad-hoc upgrades |

## HTTP 503: what is established

The old symptom is consistent with unavailable configuration, not proof of a scoring/UI
bug. In this main workspace, SUPABASE_URL and all nine runtime DSNs are currently blank.
Settings loads .env relative to process working directory. scripts/debug-backend.ps1
changes cwd to backend and performs a JWKS preflight; running uvicorn from another
worktree or cwd may select a different/missing .env. Do not copy credentials into
Gemini's worktree as an automatic repair.

A healthy /health only proves process liveness. Missing Learning DSN creates no career
repository; a verified request to GET /v1/goals then fails closed with
database_unavailable. Missing Supabase URL means no verifier; a supplied Bearer request
can fail auth_unavailable before repository access. Missing Identity DB also prevents
real /me/active-account checks. After settings are explicitly provisioned/loaded, network,
TLS, role grants, migrated schema and real user status still require read-only checks.

No current HTTP 503 was observed on a running local listener. Do not report the
historical error as still occurring. No credential was filled, copied or rotated.

## Required runtime configuration

Use separate secret injection for each process. backend/.env.example documents names,
not operational values. ModuleDatabase verifies exact dedicated login, NOINHERIT,
NOSUPERUSER, NOBYPASSRLS, no extra capability membership, TLS verify-full and the
bundled CA. Nonempty DSN syntax is not proof that the login exists or can connect.

| Setting | Restricted identity / purpose | Current main local |
| --- | --- | --- |
| SUPABASE_URL | Expected project yfckoueypahwxajjhqmb, public origin; JWKS/issuer/audience/auth session | Missing |
| DATABASE_URL | tn_identity_api -> tn_identity; /me and account state | Missing; staged separately |
| LEARNING_DATABASE_URL | tn_learning_api -> tn_learning; catalog, goals, plans, practice | Missing; staged separately |
| CONTENT_DATABASE_URL | tn_content_api -> tn_content; authoring/reviews/Expert reports/sources console | Missing; staged separately |
| ASSESSMENT_DATABASE_URL | tn_assessment_api -> tn_assessment; INITIAL/REASSESS/results | Missing |
| AGENTS_DATABASE_URL | tn_agents_api -> tn_agents; AI jobs/learner context | Missing |
| RAG_DATABASE_URL | tn_rag_api -> tn_rag; ingestion/retrieval/source activation | Missing |
| OPERATIONS_DATABASE_URL | tn_operations_api -> tn_operations; Admin accounts/audit/overview/provider config | Missing |
| MAINTENANCE_DATABASE_URL | tn_ai_maintenance_api -> tn_ai_maintenance; restricted enumeration/cleanup only | Missing; scheduler/maintenance process, not broad API privileges |
| PROVIDER_WORKER_DATABASE_URL | tn_provider_admin_worker_api -> tn_provider_admin_worker; provider probes/index workers | Missing; separate worker process, not web runtime credentials |
| AI_POLICY_OPERATOR_DATABASE_URL | tn_ai_policy_operator_api -> tn_ai_policy_operator; signed registry import/CAS/revoke | Operator process environment only, never web or browser |
| AI_CONFIGURATION_ENVIRONMENT | Exact non-default environment across policies/revisions/pins | Unconfigured |
| AI_KEYRING_DIRECTORY / AI_POLICY_TRUST_DIRECTORY | Separate private KEK/integrity mount and read-only public signer trust | Missing |
| R2_ENDPOINT, R2_BUCKET, R2_ACCESS_KEY, R2_SECRET_KEY | Private business source storage, checksum/conditional-create; scoped service credential | Missing |
| OPENAI_API_KEY | Legacy ai-v1 adapter only; not a substitute for managed encrypted revisions | Missing; do not add dummy/unapproved key to unblock ai-v2 |
| CORS_ORIGINS | Explicit Admin origin allowlist matching actual development/deployed URLs | Default local origins configured; deployed origins unverified |

The manual provision_identity_db.py helper supports ONLY identity/learning/content.
Do not assume it provisions the remaining identities, execute it as a check, or reuse
the three staged passwords across modules. Provision/rotate/grant changes require a
separate operator-approved action after role/schema inspection.

### Authentication and clients

- Flutter public configuration: SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY and API_BASE_URL;
  mobile additionally GOOGLE_IOS_CLIENT_ID / GOOGLE_WEB_CLIENT_ID. No database/provider
  key in Dart defines. OAuth redirect, Android package/certificate and iOS bundle client
  settings must be checked against the actual test build, not changed automatically.
- Emulator localhost works with an active adb reverse mapping and host listener.
  Physical iPhone/Android cannot assume host localhost. Admin needs explicit correct
  HTTPS/API origin and CORS. Auth sign-in success is not /me database success.
- Use separate active learner, expert-only, admin-only, combined-role and locked test
  accounts in an authorized isolated environment. No admin-implies-expert shortcut.
  Never export JWT/session tokens to public evidence.

### R2 separation

iterprep-assets / assets.tracnghiem247.click is the existing public UI asset bucket.
It does not supply private knowledge storage, worker credentials or active source
provenance. iterprep-staging is private per operator input; its current settings and
rights are not verified. Do not substitute the public asset bucket for R2_BUCKET.
Private object policy, conditional create/checksum, size/MIME, owner scope and source
withdrawal must pass separate authorized tests. Do not change objects in this audit.

## Deployment / worker readiness

- deploy/compose.yaml starts only the API, no scheduled worker. Existing runtime tooling
  accepts a reviewed GHCR private digest, serialized rollout/health/three-module checks
  and rollback; it does not migrate or provision newer modules.
- deploy/runtime/check_modules.py checks only Identity/Learning/Content, READ ONLY and
  rollback. Passing it does not cover Assessment, Agents, RAG, Operations or workers.
- No current VPS digest/config/image age was queried. An old healthy image may lack
  current routes/migrations. Operator should report image digest/source SHA, sanitized
  module outcomes, secret-mount availability and scheduler status without resolved
  docker compose config, env output, database strings or raw provider errors.
- Publication to GHCR follows successful main CI. CD requires ITERPREP_CD_ENABLED=true;
  repository variables were empty at the merge gate, so no CD enablement was performed.
- scripts/ai_worker.py supports owner/scheduler/maintenance. Its execution path currently
  requires AGENTS_DATABASE_URL **and legacy OPENAI_API_KEY**, then constructs the managed
  resolver. This was the preparation-time CLI gap. The focused runtime fix now makes the legacy
  adapter optional for managed jobs; see [current runtime checklist](runtime-readiness.md).
  Do not add a fake key, bypass gates or silently fall back to legacy.
- scripts/provider_worker.py is independent: dedicated worker DSN, environment, trust/key
  mounts; --index-builds additionally needs authorized private storage. Live execution
  is explicitly gated by --allow-live-provider-cost and signed cumulative permits.
- Maintenance-only calls can mutate queues/reservations. They were NOT run in this audit.
  Operator must arrange bounded scheduling, recovery/expiry cleanup, graceful shutdown,
  monitoring and conservative unknown-usage accounting; API liveness does not do that.

## Data and policy readiness blockers

Real assessment additionally requires valid PUBLISHED framework + exact scale/version
link, explicit accepted measurement/boundary/stop/selection config, approved VALID
OPERATIONAL questions, appropriate active parameters and independent-family coverage.
Do not publish the DRAFT frameworks or convert EASY/MEDIUM/HARD into IRT values just
to make readiness green. Accepted Muse bank remains research-candidate material until
a legitimate reviewed/calibrated operational path exists; hosted current state is unknown.

Personalized learning requires usable published evidence/current goal, exact policy,
active sources and eligible provider/index provenance. AI DRAFT is not PRACTICE_READY.
Practice requires exact-content Expert release and active sources. Reassessment needs
independent unexposed families, compatible scale and correct post-study/practice timing.
No setting alone creates scientific evidence or removes these guards.

## Local repository migration inventory

These are **required files in source**, not a Cloud applied/pending report.
Before any separately approved rollout: operator performs READ ONLY reconciliation of
supabase_migrations.schema_migrations and pg_roles/grants/RLS/function identities, records
version gaps and current PUBLISHED/ACTIVE state, and preserves backups. CLI operations
that create temporary login roles are not a read-only substitute. Do not reset/restore
the project. Preserve Auth users, application data, storage references and immutable
audit/receipts. Backup/PITR availability, encrypted schema/data/roles export coverage,
offsite access and restore rehearsal in a new isolated target need operator verification.

| Source migration | SHA-256 of current file bytes |
| --- | --- |
| [20261208091409_identity_content_baseline.sql](../supabase/migrations/20261208091409_identity_content_baseline.sql) | 9e6cfdd8b9378ba669b7587d6a603c986180dd4cfbcd1cc0062bb251ab394b69 |
| [20261208095400_full_business_schema.sql](../supabase/migrations/20261208095400_full_business_schema.sql) | dbf398dfbf25c489078ca5f76723e463670a58e464c999ef415f113b678250dd |
| [20261208095401_module_runtime_permissions.sql](../supabase/migrations/20261208095401_module_runtime_permissions.sql) | 4b078ea775f5619eeb1b6a2f4afa5e500747a690d41d5beec1ceebce27cbe2c8 |
| [20261208095416_database_invariants.sql](../supabase/migrations/20261208095416_database_invariants.sql) | 3cdbceb3507e2507b1fbeb3045e3f3e2d5da253863694b4081d31bc9686c5599 |
| [20261208101120_optimize_module_policies.sql](../supabase/migrations/20261208101120_optimize_module_policies.sql) | 538b338c990aa01632764c459c13c379bdd7aef7838c3c1074d0975fb1c5118f |
| [20261208102414_identity_backend_access.sql](../supabase/migrations/20261208102414_identity_backend_access.sql) | 159bb15b95a9ce501bff1ece847f7f47e3b123d7ec2db01390bfd2490a48473c |
| [20261208103839_career_api_access.sql](../supabase/migrations/20261208103839_career_api_access.sql) | efdf04ae93795142a023698371b552ac538188ab0889dc8b7a2c2e5c2ea86983 |
| [20261208113054_content_authoring_api.sql](../supabase/migrations/20261208113054_content_authoring_api.sql) | 7154f4962002721135c42addf9ce6e60fc1f246131c70b683673e1ea1644f747 |
| [20261210032224_question_bank_authoring.sql](../supabase/migrations/20261210032224_question_bank_authoring.sql) | 052bfb3d55a528bb5a1b789604373e296959dc4934c7503d4ee14392b41fc3d6 |
| [20261210044136_question_import_source_payload.sql](../supabase/migrations/20261210044136_question_import_source_payload.sql) | ebd221d40c5e591d7606eb265b9bc95c3e1b23ae0aee265cac1a6e52ec7812b7 |
| [20261210064940_assessment_service_access.sql](../supabase/migrations/20261210064940_assessment_service_access.sql) | 60088310027e8a3c785c63c8d3f52b376d5c33fa790596c211e6af8e022d7d33 |
| [20261210073504_assessment_scale_and_withdrawal_guards.sql](../supabase/migrations/20261210073504_assessment_scale_and_withdrawal_guards.sql) | 9f3e42cb199a238f3c21d6171d47451254b271d8b8ab068a8b1d3db7eb857514 |
| [20261210114932_ai_agent_rag_runtime.sql](../supabase/migrations/20261210114932_ai_agent_rag_runtime.sql) | f9a50e144422b0ce90dff6ceba902d4c040875aa20b671fc20ad0306137125e9 |
| [20261210131313_ai_policy_revocation_duplicate_finalization.sql](../supabase/migrations/20261210131313_ai_policy_revocation_duplicate_finalization.sql) | 5235fe2c59d4fa49bc50cd3f773aa8fae8a723cebde934b986c3a587e13fdfaf |
| [20261210140405_ai_worker_maintenance.sql](../supabase/migrations/20261210140405_ai_worker_maintenance.sql) | 333070d9d39bac2033da1f56fbe13b652963e6542b58159e618a032cc2b3fe44 |
| [20261210140450_source_ingestion_quota.sql](../supabase/migrations/20261210140450_source_ingestion_quota.sql) | 8df487e1703e062b0c15cad122ef3618c9973ff7399c8b10dd762b04e4ddd31e |
| [20261210141346_learning_practice_contracts.sql](../supabase/migrations/20261210141346_learning_practice_contracts.sql) | c8f8d5e5a7feb5f347ebe43b5b224d8733c0ab5471cc0fa84a952c98a8a2843c |
| [20261211013933_learning_temporal_recovery_review.sql](../supabase/migrations/20261211013933_learning_temporal_recovery_review.sql) | 15961ec643ef0cfd708699404c3e5efccbd9067e560f70e9e5338a67a06a9e20 |
| [20261211142752_ai_provider_configuration.sql](../supabase/migrations/20261211142752_ai_provider_configuration.sql) | 7b1b5f92cf57f8ab6b701041720fa31bb2344efbba059f1c725930b5b1070bdd |
| [20261215021153_ai_provider_review_guards.sql](../supabase/migrations/20261215021153_ai_provider_review_guards.sql) | 656fedfa862af6b274036cec54d2064b1fce41e8bb690a42b5423fe9da354291 |
| [20261215041037_ai_provider_runtime.sql](../supabase/migrations/20261215041037_ai_provider_runtime.sql) | 942ec6efe7c36e86ffcf2a4ce526f46bc0652272fa9c84c6888750b14dfb6c33 |
| [20261215053458_rag_derived_indexes.sql](../supabase/migrations/20261215053458_rag_derived_indexes.sql) | 068340201de99dd41415a7e1648b925a5104eb4b53509d1c992014c390af3a52 |
| [20261215101000_ai_verification_activation.sql](../supabase/migrations/20261215101000_ai_verification_activation.sql) | 414ac55bd9b2c983313f97830bddb901a573d6519ef844e14931067b5bc94982 |
| [20261216040000_admin_console.sql](../supabase/migrations/20261216040000_admin_console.sql) | 683394e7cc3271d0cd598fa6abe632ecc67b6f9386541641b0a38a96ffb062a6 |

No hosted migration was applied. In particular the existing unmerged-at-review console
migration now includes F01; do not edit a previously applied migration in a real target.
If any target already applied older bytes, STOP and design a separately reviewed forward
repair migration; never rewrite its migration history or assume filename equality is enough.

## Exit gates and next approvals

1. Operator chooses development/staging target and confirms preservation/backup needs.
2. Reconcile hosted schema/roles/data read-only; approve any provisioning/migration separately.
3. Explicitly inject correct module configuration into the intended process cwd/container.
4. Verify liveness, JWKS, real /me and /goals, every configured restricted DB capability,
   and CORS/real-device routing. No secret-bearing logs.
5. Resolve legitimate content/measurement readiness, not fixture bypasses.
6. Obtain [exact A6.2 approval](a62-operator-approval-checklist.md); no calls yet.
7. Execute [role-based scenarios](product-acceptance-scenarios.md) in isolated scopes,
   recording PASS/FAIL/BLOCKED/NOT_RUN and exact revisions. Hosted deployment,
   operation activation and real-data acceptance have separate approval gates.

Validation: 3 new acceptance documents, 31 existing local references and all 24 current
migration byte hashes checked; offline exporter manifest/hash/fail-closed gates PASS;
Ruff check/format PASS (191 existing backend files). No business test rerun is claimed
for this documentation-only branch; merged-main CI supplies regression evidence.

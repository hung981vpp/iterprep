# A2 provider configuration control plane

A2 adds management and persistence only. A1 transport stays independent; legacy
`AIService`, LangGraph, RAG, assessment and workers retain their existing routing.
No live compatibility evidence is created. This section records the A2 baseline;
subsequent A3-A6.1 contracts are documented separately.

## Authority and immutable revisions

`operation_configs` remains the single ACTIVE routing authority. Provider VERIFIED
is eligibility, never routing. This release cannot promote a provider to VERIFIED,
a credential to USABLE, a test job to RUNNING/SUCCEEDED, or an ai-v2 config to ACTIVE.
The SQL guard rejects premature activation even outside HTTP. DRAFT ai-v2 bindings
have typed provider/budget foreign keys; no derived RAG tables are created.

Six new private RLS tables: `ai_provider_versions`, `ai_provider_credentials`,
`ai_admin_jobs`, `ai_security_policies`, `ai_budget_policies`,
`ai_operator_policy_heads`. Three nullable operation-config FKs and nullable
`request_receipts.integrity_key_version` are additive. Legacy rows are not backfilled.
Every private FK has a supporting index. Revision payloads are immutable. Rotation
creates a new credential/provider revision. Retirement never switches configs or
revokes a shared credential. Revoked credentials/policies cannot be revived.

## Credential custody

Direct pinned dependency: cryptography 51.0.1. Each secret uses a random 32-byte DEK
and AES-256-GCM with independent 12-byte payload/wrapper nonces. AAD binds credential
UUID, provider key, purpose, canonical HTTPS prefix, environment and format version.
The wrapped DEK additionally binds its KEK version/domain. Rewrap preserves payload,
credential ID and provider fingerprint; wrapper CAS and audit are atomic.

Operator-mount `AI_KEYRING_DIRECTORY` contains separate `kek.json` and `integrity.json`:
`{"current":"<version>","keys":{"<version>":"<base64-32-byte-key>"}}`.
These are local key-file shapes, never example keys. Use restrictive directory/ACL
permissions; POSIX files must have no group/other access. Windows operators must set
NTFS ACLs. Do not put mounts in Git, images or database dumps. Retain prior integrity
keys for receipt replay, and required KEKs for recovery. No global key cache or
process-environment mutation is used. Python does not guarantee memory zeroization.

`AI_POLICY_TRUST_DIRECTORY/trust.json` is a separate operator-owned read-only public
trust mount: key ID -> `{state: TRUSTED, public_key: <base64 Ed25519 public key>,
environments: [...], kinds: [SECURITY, BUDGET]}`. Signing private keys stay outside
backend/DB/image. Mount directories so atomic key/trust-file replacement is visible.
No Admin endpoint reveals plaintext, ciphertext, key suffix, raw secret hash or DEK.

## Signed operator registries

The strict version-1 documents are `SecurityDocument` and `BudgetDocument` in
`backend/app/agents/provider_configuration/policies.py`. Canonical representation is
ASCII JSON, sorted keys, compact separators, no NaN; SHA-256 is over those exact
bytes. Signature input is `ITERPREP_POLICY_V1` + NUL + canonical bytes (Ed25519).
Persist original canonical text, parsed JSON, digest, signature, key ID, provenance,
validity, environment and version. PostgreSQL checks digest/identity/schema fields;
operator tool **and consuming API** verify signature and mounted trust independently.
The dedicated operator is a trusted import authority; SQL does not claim to verify
Ed25519 or trust a caller-supplied verified flag.

Security revisions allow exact canonical HTTPS prefixes/profiles and bounded A1
limits. They cannot relax A1 DNS/TLS/private-address, proxy, redirect or header floors.
API reads authoritative current heads inside each privileged transaction. Candidate
admission intersects its pinned security policy with the current security guard.
Widening does not rewrite old pins. Expiry, revoke or missing trust fails closed.
Normal head replacement retains old AVAILABLE revisions; rollback needs a higher
signed revision, not revival of a revoked row or lower-epoch replay.

The Admin policy read includes typed transport limits only for the successfully
verified current SECURITY head. It returns no limits for unavailable/untrusted
policies. The provider form uses this read-only projection instead of asking for
UUID/version/digest/environment and transport ceilings. The existing create command,
exact pin, current-guard intersection, encryption and receipt identity are unchanged.

Budget documents are independent for PROVIDER_TEST, AI_EXECUTION and INGESTION.
Only PROVIDER_TEST admission is integrated in A2. Other classes do not silently
replace Phase 8/9A quotas. Stable accounting is ENVIRONMENT_CLASS_V1 with a fixed
unit definition; incompatible unit changes are rejected. Window reservations include
old policy keys/versions and expired/cancelled rows, conservatively retaining unknown
usage. Deadline expiration releases concurrency, not historical reserved spend.
A bounded operator expiry function terminalizes queued rows; no worker is installed.

### Restricted operator command

Supply `AI_POLICY_OPERATOR_DATABASE_URL` only to the local operator process, using
`tn_ai_policy_operator_api` and `sslmode=verify-full`; do not configure it on the web
application. The tool does not load `.env` or accept secret values as arguments.

```powershell
python scripts/ai_policy_operator.py REGISTER_SECURITY --payload <signed-policy.json> --environment <environment> --expected-epoch 0 --operation-id <uuid>
python scripts/ai_policy_operator.py HEAD_SECURITY --payload <id-only.json> --environment <environment> --expected-epoch 1 --operation-id <uuid>
```

Other commands: REGISTER_BUDGET, HEAD_BUDGET, REVOKE_SECURITY, REVOKE_BUDGET, REWRAP.
The latter takes only an ID; it reads encrypted wrapper/AAD metadata, never ciphertext
payload, and rewraps with the current mounted KEK. Successful identical operator replay
precedes lifecycle revalidation; changed request conflicts. CAS, monotonic epochs,
policy mutation and safe audit are one transaction under exclusive `(247,9)`.

## Bootstrap and test jobs

No AI provider, goal, assessment, framework, RAG index or ACTIVE operation config is
needed for policy import or candidate/test admission. A matching standalone signed
PROVIDER_TEST budget must contain an exact candidate/purpose live permit with
explicit backend-access/data-use authorization, units and expiry covering deadline.
Absent permit means zero jobs/calls. Both pinned and current budget guards apply.

`POST /tests` persists QUEUED intent and a bounded reservation, exact policy/provider/
credential fingerprints and `operation_config_id=NULL`. It returns
`execution_available=false`, A3_WORKER_NOT_IMPLEMENTED. This is **not** a capability
PASS or authorization to execute in A2. A6 still requires separately scoped owner
approval. Synthetic fixtures can exercise admission but never verify an operational
provider; there is no success/promotion path. No provider is called in this release.

## Database identities and fencing

`tn_operations_api` SET ROLE only tn_operations, NOINHERIT/NOBYPASSRLS/NOLOGIN until
separately provisioned. `OPERATIONS_DATABASE_URL` is checked for exact login and
verify-full, then ModuleDatabase checks server role attributes/membership.
Admin commands recheck ACTIVE account/current admin DB grant; JWT metadata grants
nothing. `tn_ai_policy_operator_api` belongs only to its separate capability.
No service_role, superuser or BYPASSRLS is used by runtime.

SECURITY DEFINER functions have empty search_path and dedicated non-login,
non-bypass owners with explicit table/column grants and RLS. Admin cannot SELECT the
credential table or import/change operator policies. Operator can access only signed
registries, heads, its own safe replay audit and encrypted DEK wrapper metadata.
It cannot read learner context or credential ciphertext. Legacy module grants stay.

Mutation order: policy fence `(247,9)` -> test quota `(247,10)` -> rows -> audit and
receipt. No network request or external execution occurs under these transactions.
A2 adds no source/evidence/prerequisite lock inversions; existing guards are unchanged.

## Admin API

All paths below are prefixed `/v1/admin/ai`. Require a valid bearer session plus
current ACTIVE DB admin grant. Responses are no-store and allowlisted Pydantic
models; validation errors omit all raw input. Secret writes use actual-body 64 KiB
bounds, not just Content-Length. Deployment TLS and secret-safe APM/body logging
remain operator responsibilities. Only explicit allowlisted auth fields are accepted.

| Method/path | Contract |
| --- | --- |
| GET /providers | limit 1..100/default25, purpose/state, signed cursor |
| POST /provider-versions | Immutable DRAFT, replace or destination-bound reuse; fixed mask |
| GET /provider-versions/{id} | Safe exact revision, UNKNOWN capabilities/blockers |
| GET /provider-versions/{id}/test-readiness | Consistent target/readiness, no network |
| POST /provider-versions/{id}/tests | Independent queued intent/reservation; no execution |
| POST /provider-versions/{id}/verify | A6.1 exact signed acceptance + persisted evidence; cannot submit fake evidence |
| GET /jobs/{id} | Current admin and owning actor only, safe status; no raw pins/context |
| POST /jobs/{id}/cancel | Terminal cancellation; reservation remains in window |
| GET /provider-versions/{id}/impact?action=RETIRE | Safe counts and signed preview |
| POST /provider-versions/{id}/retire | Fenced, acknowledged preview, no routing switch |
| GET /credentials/{id}/impact?action=REVOKE | Metadata-only preview |
| POST /credentials/{id}/revoke | Local irreversible revoke, no upstream call |
| GET /policies/current | Exact refs/validity/signature status and epochs, no keys |
| GET /operation-configs/current | 200/null NO_ACTIVE_CONFIG vs DB error503; ETag |
| GET /operation-configs | Safe version history/status, cursor |
| GET /operation-configs/{id} | Named immutable refs, no unrestricted settings |
| POST /operation-configs | Copy full source, replace approved AI section, DRAFT only |
| GET /operation-configs/{id}/ai-readiness | A3/A4 unavailable gates |
| GET /operation-configs/{id}/impact?action=ACTIVATE or ROLLBACK | Signed observed impact |
| POST /operation-configs/{id}/activate | Explicit503, SQL also blocks ai-v2 ACTIVE |
| POST /operation-configs/{id}/rollback | New DRAFT from currently eligible historical refs; no revival |
| GET /readiness | Independent bootstrap plus explicit stage blockers |
| GET /indexes and /indexes/{id} | 503 A4 unavailable, not fake empty indexes |

GET uses a single REPEATABLE READ READ ONLY transaction. Snapshot refs observe
policy/catalog/operation epochs, not leases. Catalog cursors bind environment/filter,
high-water mark, immutable time/ID ordering and epoch; stale409, malformed422.
Impact tokens expire after 300 technical seconds, bind action/target/environment/
epochs and aggregate counts. Mutations require If-Match operation-head:<epoch> and
acknowledged_maximum; larger impact or structural change returns409. Successful
receipt replay precedes expiry/lifecycle checks, while current authorization remains.
No learner IDs or internal contexts appear in impact summaries.

All mutation receipts require UUID Idempotency-Key; secret-bearing request identity
uses domain-separated HMAC-SHA256 and retained key version, never bare API-key SHA.
Receipts/audit store IDs and safe outcomes only. Same key/different body or If-Match
conflicts. Business change/audit/receipt are atomic. Known SQL errors normalize to
fixed codes, never raw query/provider/exception text. PT429 identifies only the
known reservation-limit rejection. Generic P0001/audit failures are not disguised as
quota exhaustion; they roll back and normalize to database unavailable.

### Errors and evidence

401 invalid_access_token; 403 forbidden; 404 resource_not_found; 409
idempotency_conflict/configuration_conflict/impact_changed/credential_binding_mismatch;
422 invalid_configuration_request; 429 admin_test_quota_exceeded; 503
configuration_database_unavailable/operator_policy_unavailable/key_material_unavailable/
policy_bootstrap_required/ai_v2_runtime_unavailable. Every HTTP error has an opaque
internal correlation UUID; it is not fabricated provider evidence.

SYNTHETIC_CONTRACT/isolated fixtures establish code contracts only. Real capability
compatibility and semantic AI quality are separate A6 activities and remain NOT_RUN.
The only initial generation candidate remains Xingchi Responses / gpt-6-luna;
backend access, auth and strict-schema compatibility are unverified. Embeddings are
independent and not configured by a generation model name or dimension guess.

## Rollback and limits

Migration `20261211142752_ai_provider_configuration.sql` is local-test-only here.
LOGIN/password provisioning is separately authorized; none is performed on Cloud.
To roll back application exposure, disable the operations pool/config-management
routes in the prior application release; preserve A2 encrypted rows and receipt keys.
Legacy ai-v1 rows/settings/jobs remain untouched. Do not drop populated history or
restore a stale dump over current data. A destructive schema reversal requires a
separate reviewed backup/retention plan; for an empty disposable DB, reverse new
triggers/functions/FKs/indexes/tables/roles in dependency order inside a transaction.
Never remove shared Phase 4-9A objects or reset operation config history.

Remaining gates: A3 exact runtime resolver/leases/preflight/finalize and worker cleanup;
A4 derived index and validated semantic-space reuse; A5 Admin UI; A6 authorized live
compatibility and separately labeled semantic evaluation. Neither historical DRAFT
nor an old VERIFIED row is indefinite use permission. Existing Phase 8/9A job
invalidation and stale-plan recovery semantics continue unchanged.


## A2 review follow-up F01-F04

Additive migration: `20261215021153_ai_provider_review_guards.sql`. The reviewed A2
migration and historical artifacts remain unchanged. No new tables/runtime worker,
RAG index placeholders or operational activation path are introduced.

### Scoped, cumulative permits (F01)

Budget registry schema **2** requires each permit to declare: stable UUID, exact
provider revision ID, candidate_sha256, environment, model, purpose,
actor_scope `{kind: ADMIN_ALLOWLIST_V1, actor_ids: [sorted unique UUIDs]}`,
evidence_class LIVE_COMPATIBILITY, valid_from/expires_at, max_calls, max_units,
unit_definition_id and authorization_ref plus explicit backend/data-use approval.
The actor must also have a current ACTIVE account/admin DB grant. The exact config
fingerprint binds destination, protocol/auth profile, credential and policy revision;
model names or IDs alone never establish compatibility.

`authorization_ref` identifies a **distinct authority grant**, not a generic ticket
reused for unrelated authorizations. Multiple explicitly authorized grants under one
owner approval need distinct scoped references. The same UUID/reference cannot be
aliased or redefined across signed budget revisions, keys or retired policies; a
reference/UUID collision with changed scope/limits/units is a conflict. A genuinely
new authorization requires a separately signed new grant ID/reference, not relabeling
an exhausted grant. Neither HTTP nor an Admin JWT can mint one.

The immutable policy documents hold grant definitions; ai_admin_jobs is the existing
reservation ledger. Under `(247,9)` then `(247,10)`, admission sums **all admitted jobs**
for the permit UUID, across policy versions, actors and all lifecycle states. Each
job reserves one call and its worst-case units. This lifetime authorization is
separate from the rolling-window/concurrent budget guards. Replay consumes nothing
again. Cancellation/expiry/failed or unknown execution does not refund authorization
in A2. A3 must not silently reinterpret these reservations as exactly-once provider
calls or actual paid usage. No execution exists here.

Historical budget schema 1 documents and jobs remain byte-for-byte unchanged, but
unscoped permits cannot admit new work. No current hash/actor/evidence scope is
backfilled onto an old approval. The operator must register a fully explicit schema-2
revision with newly authorized grants, then CAS-update the head. Existing ai-v1 runtime
operation policy behavior remains unchanged; A2 registries do not hot-swap its routing.

### One proposed deadline, both boundaries (F02)

The service obtains admission time and a proposed execution deadline from PostgreSQL.
It checks signatures and exact scopes, then requires **both pinned and current**
security/budget policies and both matching permit definitions to cover that same
deadline. Host clock time is not used for this admission decision. Valid-from must
already hold; expiry equality is covered, any later deadline is rejected.

The guarded SQL helper independently repeats scope, state, reference, budget and
interval checks under the fences, limits the proposed deadline to the requested
bounded duration, and persists exactly that timestamp. It does not recompute a later
deadline after validation. Expired/revoked policies fail closed. Boundary tests compare
exact expiry and expiry+1 microsecond while expiry is comfortably in the future;
expired history fixtures use dates well in the past, with no timing sleeps.

### Safe audit ownership (F03)

Successful Admin mutations emit a fixed server-owned reason_code, explicit before /
source / after refs, fingerprints and policy/catalog/operation epochs in the same
transaction as the mutation and immutable receipt. Source and new draft identities
are separate. Operator records retain exact policy refs and before/after head epochs;
rewrap records credential identity/envelope transition, never wrapped DEKs or keys.
Expiry batches record bounded job IDs and QUEUED->EXPIRED transitions, with a fixed
DEADLINE_EXPIRED code. Repeating an empty cleanup produces no duplicate transition.

Free-form legacy `reason` input remains part of secret-safe HMAC request identity but
is **never** persisted in audit, receipts or logs. Bodies, credentials, ciphertext,
headers and private contexts are not copied into audit. Provider fingerprints retain
the existing canonical config SHA-256. Operation audit refs explicitly label the
independent `PG_JSONB_TEXT_SHA256_V1` fingerprint over UTF-8 PostgreSQL jsonb text;
this is not silently equated with the API's canonical-JSON fingerprint algorithm.

HTTP ingress owns denied-authorization/destination telemetry: fixed reason code and
internal correlation UUID only. It does not log JWT/body/URL/reason text. A denied or
locked actor cannot insert a privileged domain audit row; do not broaden RLS/grants
for this. Database authentication/direct-SQL denials belong to operator-managed DB
security logging. These are security telemetry responsibilities, not a claim that a
rolled-back business transaction durably wrote audit_events. Configured production
log retention/sink is outside this task. Audit write failure rolls back the mutation
and receipt; PT429 remains specific to known budget/permit exhaustion.

### Source-correct rollback (F04)

Rollback uses source_id for impact/readiness/eligibility checks and a separate fresh
UUID for the new DRAFT. The additive nullable ai_source_config_id FK records lineage;
responses and safe read projections expose source_config_id. Rollback impact counts
unfinished jobs/plans referencing the actual source as dependency context; cloning a
draft does not invalidate those jobs or replace ACTIVE configuration.

Both service and SQL revalidate historical provider/credential state, exact purpose /
environment / binding, pinned/current signed security policies, destination/profile /
limits, embedding registry identity where applicable and pinned/current execution
budget refs where supplied. The service verifies signatures; SQL verifies mutable
availability/validity under the fence. No grid, model, key, policy or source is swapped.
Incomplete drafts may remain incomplete; A2 does not declare them executable.

The source settings/history stay unchanged. The new draft copies settings into a
higher configuration version; it never reactivates the source or resurrects revoked
credentials/providers. V2 revision payload/version/lineage are immutable and RETIRED
cannot return to DRAFT. ACTIVE ai-v2 is still blocked. A3/A4/A6 runtime/index/live
acceptance remain separate review gates.

### Upgrade / rollback

Upgrade preserves old signed payloads/hashes/grants/function owners, adds an indexed
nullable source FK, lifetime-permit/indexed identity checks and guarded helpers. New
helper execution is private and restricted; no additional credential payload grant.
No Cloud apply or runtime login provisioning is performed. To roll back application
exposure, disable the new management entry points while retaining encrypted history,
policy revisions and receipts. Do not downgrade guards to re-enable legacy permits,
drop populated lineage/history or restore a stale DB backup. Any destructive schema
reversal requires a separate reviewed data-retention/backup plan.


## A3 integration note

The original milestone above is preserved as review history. A3 now consumes the A1
ports in a separate private leased provider-test worker and injects the exact resolver
into API/legacy worker composition. See [A3 runtime contract](ai-provider-runtime.md).
Queued intent is not live acceptance; ai-v2 index admission/promotion remain unavailable
until their A4/A6 gates. No historical keys, capability evidence or jobs are backfilled.


## A6.1 current activation contract

[A6.1](ai-verification-activation.md) supersedes the historical unconditional activation
refusals above only for complete VERIFIED_V1 bindings. A6_REQUIRED drafts remain blocked.
Signed SECURITY documents optionally contain exact per-purpose provider_acceptances;
Admin verify consumes persisted worker evidence and creates immutable revision-bound
proofs. A fresh impact/CAS/If-Match transaction can then replace ACTIVE after full policy,
permit, index, scope and evidence validation. TEST has a separate explicit scope and cannot
verify an operational provider. Real live compatibility/activation remain NOT_RUN.

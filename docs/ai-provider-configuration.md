# A2 provider configuration control plane

A2 adds management and persistence only. A1 transport stays independent; legacy
`AIService`, LangGraph, RAG, assessment and workers retain their existing routing.
No live compatibility evidence is created. A3/A4/A6 remain unavailable.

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
| POST /provider-versions/{id}/verify | 503 until A3/A6; cannot submit fake evidence |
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

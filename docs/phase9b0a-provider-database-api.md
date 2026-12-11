# Provider management - proposed database and API contracts

DESIGN ONLY. No SQL migration, login, API route or production setting is created.
See [architecture](phase9b0a-provider-management.md) for the audited baseline and
[security](phase9b0a-provider-security.md) for credential and transport requirements.

## Storage model

Reuse app_private.operation_configs, embedding_models, ai_runs, request_receipts,
audit_events, source_versions, source_skills and source_chunks. Keep them outside
Supabase's client Data API. Do not put keys in operation_configs.settings or ai_runs.
The new tables below have separate responsibilities; no parallel learner/assessment
store, alternate AI execution queue or new external service is introduced.

| Proposed table | Essential fields and constraints |
|---|---|
| ai_provider_versions | UUID PK; provider_key UUID + version integer UNIQUE; purpose GENERATION/EMBEDDING; parent_id FK; adapter/vendor/auth-profile versions; canonical HTTPS base_url; exact model; allowlisted request_profile/limits JSON; credential_version_id FK; embedding_space_id FK embedding_models nullable only for generation; security_policy_id; config_sha256; state DRAFT/VERIFIED/RETIRED/REVOKED; created_by/time. Immutable payload from INSERT; transitions only via guarded commands. |
| ai_provider_credentials | UUID PK; provider_key, purpose, destination origin/prefix, environment; encrypted payload, nonce, wrapped_DEK, wrap nonce, KEK version, algorithm/AAD version; status STAGED/USABLE/REVOKED; creator/time. Payload may contain bearer and a named vendor auth value, never arbitrary headers. No plaintext or reusable key hash. Rewrap changes only envelope fields through a narrow audited command; secret rotation creates a new ID. |
| ai_admin_jobs | UUID PK; kind PROVIDER_TEST/REINDEX; admin actor ID; immutable request refs/hash, provider/index/config IDs; QUEUED/RUNNING/SUCCEEDED/FAILED/EXPIRED/CANCELLED; lease token/until, attempt count, deadline; reservation/usage-known flags; bounded sanitized result. Provider-test terminal result is the immutable capability attestation. Terminal result/status cannot be rewritten. No fake learner goal or misuse of ai_runs.kind. |
| rag_indexes | UUID PK; index_key + version UNIQUE; embedding_space_id FK; build embedding-provider revision FK; exact dimensions/normalization/preprocessing contract; corpus_manifest_hash; state BUILDING/READY/AVAILABLE/FAILED/REVOKED; validation evidence; creator/time. READY/AVAILABLE content is frozen; routing is through operation_configs, not a second ACTIVE singleton. |
| rag_index_sources | PK(index_id, source_version_id); FK source_versions; pinned source checksum, chunk/text manifest hash and expected chunk count; UNIQUE coverage membership; immutable after index validation. This is a corpus manifest, not copied source text. |
| rag_chunk_embeddings | PK(index_id, chunk_id); FK source_chunks and rag_indexes; pinned text_hash; vector; byte/provenance metadata. Trigger enforces dimensions, finite/nonzero vector, exact text hash and selected corpus membership. Append-only once index is READY. No source text duplication or mutation of ACTIVE source_chunks. |

All new FKs use RESTRICT for evidence/config/history; indexes cover FKs used by
eligibility, provider-reference impact checks, queue(status, deadline, lease) and
rag_chunk_embeddings(index_id, chunk_id). RLS is enabled on each table with explicit
role policies; grants are per table/column/function, not blanket schema grants.

The operation_config and job records gain nullable typed FKs for generation provider,
embedding provider, generation check, embedding check and RAG index. ai-v2 requires
all five; legacy ai-v1 keeps them null. A DB trigger cross-checks them against the
strict nonsecret JSON snapshot and enforces check kind/status/fingerprint, purpose,
space and corpus compatibility. A provider/check cannot be substituted by editing a
snapshot. Existing ai_runs terminal, lease and budget guards remain in force.

embedding_models remains immutable. New records carry a reviewed semantic-space
contract in config (space hash, stable provider/route identity, upstream model revision,
dimensions, numeric representation and preprocessing). Do not edit/backfill historical
rows with inferred provider provenance. Provider revisions can reference the same
space only with explicit equivalence evidence; same model string/dimension is not enough.
A key-only rotation changes transport fingerprint but need not create a different space.

## Why a derived embedding table is needed

Current source_chunks has a non-null vector and a UUID derived from source/chunk text;
its trigger prohibits changing ACTIVE chunks. Merely adding another vector to the same
row, changing its model ID or reusing the same chunk UUID for a new model is invalid.
A new immutable index over existing chunk IDs preserves question_sources and other
citations. It also avoids retiring valid source content just to switch vector models.

Legacy ai-v1 retrieval continues reading existing vectors. New ai-v2 retrieval joins
rag_indexes -> rag_chunk_embeddings -> source_chunks -> ACTIVE source_versions and
existing skill/framework/level/technology scope. The embedding space is taken from
the pinned index, not the old source_chunks.embedding_model column. Update finalization
and the narrow candidate-persistence source-pin check to verify that same index row,
chunk text hash, source checksum, locator and scope. Do not weaken ACTIVE/source guards.

For new source ingestion, existing mandatory source_chunks vector/model columns remain
populated consistently; the initial derived index can reference/copy those verified
vectors under the same approved space. Do not remove old columns in this phase. For
existing data, bootstrap an index only after explicit provenance review or fresh
embedding; do not relabel unknown old vectors as a validated provider's output.

## Controlled reindex contract

1. An admin creates a REINDEX job with exact source-version scope, approved embedding
   provider/space, chunk manifest, quota policy and idempotency key. No raw-source URL.
2. Short transaction: validate admin/account/policy/source rights, snapshot ACTIVE
   source hashes and reserve ingestion-class quota; claim with lease/SKIP LOCKED.
3. Outside transactions: embed bounded existing chunk batches. Persist progress only
   if exact lease, provider and source pins remain valid; chunk rows are not modified.
4. Validate all expected members/counts/hashes/vectors; evaluate retrieval on approved
   synthetic/curated fixtures. Partial or mismatched output cannot become READY.
5. AVAILABLE is an explicit reviewed index validation, not automatic activation.
   An admin atomically activates a new operation-config revision referencing it,
   after recomputing corpus coverage and all compatibility gates under fences.
6. Old indexes stay immutable and AVAILABLE for history/eligible rollback. Source
   withdrawal excludes its chunks immediately and is checked at finalization even
   though derived vectors remain physically present. Revocation can separately block
   an index. No silent mixed-space queries or automatic nearest-model fallback.

New sources/content changes require a new corpus/index generation for ai-v2 selection;
this avoids silently changing a pinned corpus. Existing source ingestion/activation can
continue, but those sources are not automatically part of a frozen ai-v2 index. Expose
coverage/missing-source readiness. Builds can resume after crashes with the same IDs
and exact batch hashes; unknown paid usage is retained conservatively. No repeated
provider invocation is promised to be exactly once. Business/index promotion is atomic.

## Grants and runtime identities proposed

| Identity | Proposed access |
|---|---|
| anon/authenticated/service_role | No new private-table/function access. No decryption through Supabase client APIs. |
| tn_operations | Existing admin capability; add provider metadata/config commands, admin-job creation, masked reports and audit reads. Every command checks ACTIVE account + current admin grant. No plaintext read endpoint; no general learner/source-context read. |
| tn_operations_api | New dedicated login using only SET ROLE tn_operations, NOINHERIT/NOBYPASSRLS, TLS verify-full, following ModuleDatabase convention. Not currently supported/provisioned; future settings/pool allowlist needs explicit changes. |
| tn_agents / tn_rag | Only pinned provider metadata and narrowly scoped encrypted-credential resolution for an authorized run/ingestion. No credential enumeration, admin mutations or provider activation. |
| tn_provider_admin_worker / tn_provider_admin_worker_api | Proposed dedicated restricted worker capability/login for leased PROVIDER_TEST/REINDEX jobs. Claim/finish/check functions verify exact job kind, actor, lease, scope and deadline. No arbitrary execution, source browsing or learner mutation. |
| tn_ai_maintenance | Keep maintenance-only. Add bounded expiration/recovery commands for admin jobs; no decryption, provider calls, credential payload reads or arbitrary terminal edits. |

Credential-resolution functions return encrypted envelopes, not decrypted keys. They
are private, owner/lease/purpose-bound and never HTTP-exposed. If SECURITY DEFINER is
needed, use a non-login, non-superuser, non-BYPASSRLS owner with only the necessary
column rights, fixed empty search_path, row policies and explicit caller/identity
checks. Revoke PUBLIC EXECUTE. Prefer invoker functions where grants allow. No broad
UPDATE grant is added simply to lock provider/config rows. Admin-source reindex reads
are scoped to the server-approved manifest and actor authorization; existing expert
content access must not be expanded to arbitrary admin or learner browsing.

## Proposed API surface

Prefix /v1/admin/ai. All endpoints require bearer auth, current ACTIVE DB admin role,
strict DTOs, no-store responses and bounded pagination/body sizes. GET never calls an
external provider. No learner endpoints gain URL/key/model overrides.

| Method/path | Contract |
|---|---|
| GET /providers | Paginated masked metadata; filter purpose/status; no ciphertext or auth value. |
| POST /provider-versions | Atomic create immutable metadata plus new encrypted credential, or reuse an eligible same-purpose/same-destination credential ID. Client cannot submit state/version/test result. |
| GET /provider-versions/{id} | Exact version metadata, fixed secret mask/configured flag, capabilities and impact summary. No reveal action. |
| POST /provider-versions/{id}/tests | 202 admin job; server-owned synthetic suite and explicit approved budget; returns job ID. Optional model discovery is a named bounded test, not arbitrary fetch. |
| GET /jobs/{id} | Admin-owned/authorized sanitized status/results, latency, usage-known flags and individual capability states. No raw upstream request/response. |
| POST /provider-versions/{id}/verify | Explicit acceptance of matching successful test ID, data-use approval and compatibility evidence. No AI-generated approvals. |
| POST /provider-versions/{id}/retire | Block new external authorizations/finalization under policy fence; show affected jobs/configs. Immutable history retained. |
| POST /credentials/{id}/revoke | Immediate local revocation, auditing and affected-work invalidation; not a claim to revoke upstream credentials. |
| GET /operation-configs/{id}/ai-readiness | Deterministic validation of provider/check/index/policy bindings and impact; no paid request. |
| POST /operation-configs | Create DRAFT by copying full existing configuration with explicit approved AI binding changes; preserve non-AI sections. |
| POST /operation-configs/{id}/activate | Atomic replace current ACTIVE config with expected-active revision and all gates; does not silently drain old jobs/plans. |
| POST /operation-configs/{id}/rollback | Create a newer DRAFT copying an eligible historical config; caller still validates/tests/activates it. Never reactivates a retired row. |
| POST /reindexes | 202; exact source manifest, provider/space, quota-policy ID and expected hashes; no raw URLs or source bodies. |
| GET /indexes/{id} | Sanitized scope, coverage, hashes and validation state. No vectors/private text. |
| POST /indexes/{id}/validate | Explicit completeness/quality acceptance -> AVAILABLE; separate from operation activation. |

Mutations require UUID Idempotency-Key. Activation/retirement/rollback also require
If-Match for the expected pointer/revision. First check current authorization, then
lookup receipt BEFORE lifecycle/readiness validation: successful same key/body replays
its historical safe receipt even after state changes; different body/conditional headers
conflict. UI refreshes current state after replay. Secret-bearing request hashes use
keyed HMAC with separate retained hashing-key version, never a raw SHA of the key.
Receipt/audit payloads contain only IDs, safe outcomes and fingerprints; no body/key.

Example create request (placeholders only, not a configured gateway):

```json
{
  "provider_key": "00000000-0000-4000-8000-000000000001",
  "purpose": "GENERATION",
  "base_url": "https://api.xingchiapi.com/v1",
  "adapter": "OPENAI_RESPONSES_V1",
  "vendor_profile": "XINGCHI_RESPONSES_V1",
  "auth_profile": "<reviewed-provider-auth-profile>",
  "model": "gpt-6-luna",
  "credential": {"mode": "replace", "values": {"api_key": "<write-only-if-required>"}},
  "request_profile": {"structured_output": "STRICT_JSON_SCHEMA", "store": false, "stream": false},
  "security_policy_id": "<operator-approved-policy-id>",
  "reason": "Initial gateway candidate; not activated"
}
```

The actual schema has a discriminated, allowlisted credential shape for each auth
profile, including the specifically approved Xingchi header if needed. It is not a
free-form values/header map. Empty example bearer values are rejected when required;
an explicitly approved actor-only profile omits bearer instead of pretending a blank
key is valid. Reuse forbids destination/purpose changes. Saved masks are invalid inputs.

Safe response fields include id, version, state=DRAFT, config_fingerprint,
credential_version_id, credential_configured=true, credential_display="********",
capabilities with UNKNOWN status and explicit activation blockers. SecretStr alone is
insufficient: redact Pydantic error input and APM/body logging as well.

Error envelope: {"detail":{"code":"<safe_code>","correlation_id":"<opaque-id>"}}.
Proposed codes: 401 invalid_access_token; 403 forbidden/account_unavailable;
404 provider_version_not_found; 409 idempotency_conflict/config_version_conflict/
provider_not_verified/provider_revoked/credential_revoked/capability_stale/
embedding_space_mismatch/index_not_ready/corpus_incomplete/configuration_changed;
422 invalid_provider_url/unsupported_adapter/invalid_auth_profile/invalid_schema;
429 admin_test_quota_exceeded; 503 provider_test_budget_unconfigured/
key_unavailable/provider_unavailable. Do not return SDK errors or upstream bodies.

## Budget bootstrap and migration/rollback sequence

Admin tests must not require a fake learner goal or a working AI provider. Allow an
operator-approved, provider-independent admin-test budget policy in operation_configs
with AI execution disabled. It specifies version, provenance, concurrency, requests,
reservation units and rolling windows; missing policy means zero paid calls. Do not
hardcode monetary amounts or treat a concurrent reservation as cumulative cost control.
Extend quota accounting to include the new admin-job table explicitly: existing
triggers sum only existing queues/reservations. Reindex is ingestion-class paid work;
count it with source-ingestion usage under the same configured aggregate limits and
quota fence. Unknown post-crash usage is not zero and must not release cumulative quota.

Future local-only migration batches, after review:

1. Add private provider/credential/admin-job tables, indexes, RLS and guarded functions.
   Provision runtime logins separately; no passwords in migrations. Test key-envelope
   boundary with synthetic secrets, no real Cloud credentials.
2. Add nullable typed bindings to operation_configs/ai_runs. Add ai-v2 contract checking,
   lifecycle fences and maintenance compatibility; do not backfill old jobs/configs.
3. Add derived-index tables and dual v1/v2 retrieval/finalization support. No source
   vector overwrite, no automatic index promotion, no calibrated/question changes.
4. Operator reviews/registers provider versions, credentials, capability evidence and
   corpus. Activation is a separate explicit operation; no automatic data publication.

No migration filename or executable SQL is created in this design stage. A future
implementation uses the repository's migration tooling, database invariant/RLS tests
and controlled native concurrency tests before any separate Cloud approval.
Rollback before use can remove unused additive schema in dependency order. After use,
prefer routing rollback/new config while retaining history; do not drop referenced
credentials, indexes, check records or ai-v2 columns. An old binary cannot safely run
against active ai-v2 configs: disable new work and drain/expire/recover it explicitly
or use a v2-aware prior release. Schema drop/data destruction needs its own approval.

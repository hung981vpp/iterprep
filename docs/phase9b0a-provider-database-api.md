# Provider management - proposed database and API contracts

DESIGN ONLY. No SQL migration, login, API route or production setting is created.
See [architecture](phase9b0a-provider-management.md) for the audited baseline and
[security](phase9b0a-provider-security.md) for credential and transport requirements.

Reviewed design HEAD: 28022f593fbc4861268c9512867623e37789a7a9. Follow-up decisions
below remain DESIGN ONLY; no registry, API or migration has been implemented.

## Storage model

Reuse app_private.operation_configs, embedding_models, ai_runs, request_receipts,
audit_events, source_versions, source_skills and source_chunks. Keep them outside
Supabase's client Data API. Do not put keys in operation_configs.settings or ai_runs.
The new tables below have separate responsibilities; no parallel learner/assessment
store, alternate AI execution queue or new external service is introduced.

| Proposed table | Essential fields and constraints |
|---|---|
| ai_provider_versions | UUID PK; provider_key UUID + version integer UNIQUE; purpose GENERATION/EMBEDDING; parent_id FK; adapter/vendor/auth-profile versions; canonical HTTPS base_url; exact model; allowlisted request_profile/limits JSON; credential_version_id FK; embedding_space_id FK embedding_models nullable only for generation; security_policy_id FK ai_security_policies plus exact version/hash; config_sha256; state DRAFT/VERIFIED/RETIRED/REVOKED; created_by/time. Immutable payload from INSERT; transitions only via guarded commands. |
| ai_provider_credentials | UUID PK; provider_key, purpose, destination origin/prefix, environment; encrypted payload, nonce, wrapped_DEK, wrap nonce, KEK version, algorithm/AAD version; status STAGED/USABLE/REVOKED; creator/time. Payload may contain bearer and a named vendor auth value, never arbitrary headers. No plaintext or reusable key hash. Rewrap changes only envelope fields through a narrow audited command; secret rotation creates a new ID. |
| ai_admin_jobs | UUID PK; kind PROVIDER_TEST/REINDEX; admin actor ID; immutable request refs/hash, provider/index IDs, nullable operation_config_id, exact security/budget policy FKs and version/hash, evidence_class; QUEUED/RUNNING/SUCCEEDED/FAILED/EXPIRED/CANCELLED; lease token/until, attempt count, deadline; reservation/usage-known flags; bounded sanitized result. PROVIDER_TEST has operation_config_id NULL; only explicit LIVE_COMPATIBILITY evidence can qualify an operational provider. Fake contract evidence remains distinct. Terminal result/status cannot be rewritten. No fake learner goal or misuse of ai_runs.kind. |
| rag_indexes | UUID PK; index_key + version UNIQUE; embedding_space_id FK; build embedding-provider revision FK; exact dimensions/normalization/preprocessing contract; corpus_manifest_hash; state BUILDING/READY/AVAILABLE/FAILED/REVOKED; validation evidence; creator/time. READY/AVAILABLE content is frozen; routing is through operation_configs, not a second ACTIVE singleton. |
| rag_index_sources | PK(index_id, source_version_id); FK source_versions; pinned source checksum, chunk/text manifest hash and expected chunk count; UNIQUE coverage membership; immutable after index validation. This is a corpus manifest, not copied source text. |
| rag_chunk_embeddings | PK(index_id, chunk_id); FK source_chunks and rag_indexes; pinned text_hash; vector; canonical vector_sha256, original producer/check/index lineage and optional equivalence_record_id; byte/provenance metadata. Trigger enforces dimensions, finite/nonzero vector, exact text hash and selected corpus membership. Append-only once index is READY. No source text duplication or mutation of ACTIVE source_chunks. |
| ai_security_policies | UUID PK; policy_key/version UNIQUE; environment; schema_version; immutable canonical document/hash, operator/signing-key provenance, signature and validity interval; AVAILABLE/REVOKED. Operator-controlled; no secrets. |
| ai_budget_policies | Same immutable reference/provenance fields; class PROVIDER_TEST/AI_EXECUTION/INGESTION, unit definition, stable accounting scope, call/concurrency/reservation/window ceilings and scoped live permits. Independent of operation_configs. |
| ai_operator_policy_heads | One row per environment: exact current security and per-budget-class guard FKs, monotonic policy_epoch, operation_epoch and catalog_epoch. Only operator commands change policy pointers. Narrow management commands increment counters only; these counters are not a second operation-routing pointer. |
| embedding_space_equivalences | UUID PK; exact source/target space IDs/hashes, IDENTITY-only transformation, immutable evidence/provenance, validity/scope and explicit operator attestation/admin acceptance; ACCEPTED/REVOKED. Names/dimensions or numeric probes alone cannot establish equivalence. |

All new FKs use RESTRICT for evidence/config/history; indexes cover FKs used by
eligibility, provider-reference impact checks, queue(status, deadline, lease) and
rag_chunk_embeddings(index_id, chunk_id). RLS is enabled on each table with explicit
role policies; grants are per table/column/function, not blanket schema grants.

The operation_config and job records gain nullable typed FKs for generation provider,
embedding provider, generation check, embedding check and RAG index. ai-v2 requires
all five and an execution_budget_policy_id FK for ACTIVE operation configs and runnable
ai-v2 jobs. Incomplete DRAFT configs may omit pending bindings, explicitly report
configuration_complete=false, and cannot activate or create work. Legacy ai-v1 keeps
these additions null. A DB trigger cross-checks them against the
strict nonsecret JSON snapshot and enforces check kind/status/fingerprint, purpose,
space and corpus compatibility. An optional embedding_equivalence_id FK is required
when query-provider and index space IDs differ; pin its record/hash and both space hashes
in config/job snapshots. Restore validates that exact accepted proof, not a latest lookup.
A provider/check cannot be substituted by editing a
snapshot. Provider security refs are reached through immutable provider FKs and copied into the
strict snapshot; budget refs have typed FKs. Each ref is {id, version, sha256, environment},
never latest. Existing ai_runs terminal/lease/budget guards stay intact; no historical
policy refs are inferred or backfilled.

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

## Verified unchanged-vector reuse

A reindex plan classifies chunks COPY_VERIFIED, EMBED_REQUIRED or BLOCKED before paid
reservation. COPY_ONLY never silently calls a provider. A credential-only rotation
may reuse an existing AVAILABLE index directly if its approved semantic space and
corpus are identical; rebuilding/copying every vector is not compulsory. Index build-
provider refs describe provenance, not a requirement that the current query provider
have the identical revision ID. Query/index spaces must match or have the exact pinned
IDENTITY proof; query credentials/live evidence remain independently current.

Reuse is allowed only with all of these checks:

- The exact immutable space ID, or an accepted IDENTITY equivalence record binding both
  exact space hashes. Evidence covers upstream route/model revision, tokenizer/input
  preprocessing, document/query task pairing, dimensions, normalization, numeric encoding
  and distance semantics. Require stable provider provenance and explicit acceptance;
  canary vector agreement is supporting evidence only. Unknown basis means reembed with
  a stable provider or block, never infer equivalence from names/dimensions.
- Original source version/checksum, chunk ID/text_hash, locator and chunking/preprocessing
  hashes match current stored bytes. The source remains ACTIVE, in scope and permitted
  for the intended recipient/use. A changed input is not reusable unchanged data.
- Lineage identifies the original provider/check/policy refs and production time. Its
  proof was valid at production and has not been withdrawn for integrity. Old auth
  retirement or credential expiry alone does not rewrite a verified historical vector;
  expiry of an old test is not a new test of the query provider. That provider requires
  its own current eligible key and live compatibility. Revoked/integrity-invalid or
  unproven lineage, including unknown legacy vectors, cannot be reused by relabeling.
  A compromise/integrity revocation or unclear compromise reason blocks reuse pending
  explicit provenance review; do not assume every old revoked key was auth-only.
- Verify finite/nonzero values, dimensions and a versioned canonical stored-vector hash
  (proposed VECTOR_FP32_LE_V1: dimension plus stored float32 bytes). Copy exact values;
  do not normalize, truncate, convert dimensions or invent a new producing provider.

Record origin row/index, original producer/check refs, source/vector hashes, equivalence
record when used, destination index and copying job/actor. Keep original lineage and
usage; record zero NEW provider calls/paid tokens for copies, not new generation events.
Mixed builds reserve only EMBED_REQUIRED work, plus bounded local resources. Under the
existing policy/source fences, validate lease/pins before insertion. Partial copies
stay non-queryable until normal full-manifest validation. Withdrawal blocks insertion
or cutover. Existing source_chunks, citations and original vectors are never updated.
A new space/corpus must pass retrieval-policy review; do not blindly copy relevance
thresholds because vector dimensions happen to match.

## Controlled reindex contract

1. An admin creates a REINDEX job with exact source-version scope, approved embedding
   provider/space, chunk manifest, quota policy and idempotency key. No raw-source URL.
2. Short transaction: validate admin/account/policy/source rights, snapshot ACTIVE
   source hashes and reserve ingestion-class quota; claim with lease/SKIP LOCKED.
3. Copy eligible verified vectors; outside transactions embed only required bounded batches. Persist progress only
   if exact lease, provider and source pins remain valid; chunk rows are not modified.
4. Validate all expected members/counts/hashes/vectors; evaluate retrieval on approved
   synthetic/curated fixtures. Partial or mismatched output cannot become READY.
5. AVAILABLE is an explicit reviewed index validation, not automatic activation. Reused
   vectors pass the same coverage, provenance and retrieval gates as newly embedded data.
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
| tn_operations | Existing admin capability; operator policies are read-only, not importable/signable/revocable through application admin rights; add provider metadata/config commands, admin-job creation, masked reports and audit reads. Every command checks ACTIVE account + current admin grant. No plaintext read endpoint; no general learner/source-context read. |
| tn_ai_policy_operator / tn_ai_policy_operator_api | Separate proposed operator capability/login for signed policy registration/head changes/revocation. No service_role, superuser or BYPASSRLS; unavailable to application JWT admins and workers. No learner-context/secret-payload read. |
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
| POST /provider-versions/{id}/tests | 202 LIVE_COMPATIBILITY job with synthetic INPUT, standalone policies and explicit live permit; returns job ID. Optional model discovery is a named bounded test, not arbitrary fetch. |
| GET /jobs/{id} | Admin-owned/authorized sanitized status/results, latency, usage-known flags and individual capability states. No raw upstream request/response. |
| POST /provider-versions/{id}/verify | Explicit acceptance of matching LIVE_COMPATIBILITY test ID (never fake-only evidence), data-use approval and compatibility evidence. No AI-generated approvals. |
| POST /provider-versions/{id}/retire | Block new external authorizations/finalization under policy fence; show affected jobs/configs. Immutable history retained. |
| POST /credentials/{id}/revoke | Immediate local revocation, auditing and affected-work invalidation; not a claim to revoke upstream credentials. |
| GET /readiness | Independent bootstrap/control-plane state, safe blockers and feature-stage readiness; no provider/config required. |
| GET /policies/current | Current operator refs, validity/signature/revocation state and epochs; no key material. |
| GET /operation-configs/current | Nullable current safe projection, operation-head ETag and consistent usability state. |
| GET /operation-configs | Paginated safe configuration history with status, fingerprints, refs and current usability. |
| GET /operation-configs/{id} | Exact draft/historical projection and item ETag; no unrestricted settings JSON. |
| GET /operation-configs/{id}/ai-readiness | Per-gate activation/new-work readiness; no external request. |
| GET /operation-configs/{id}/impact?action=ACTIVATE | Consistent impact preview, observed counts, expected epochs and confirmation token. |
| GET /provider-versions/{id}/test-readiness | Candidate admission under standalone policies/permit, independent of AI operation configs. |
| GET /provider-versions/{id}/impact?action=RETIRE | Future-work impact distinct from operation replacement. |
| GET /credentials/{id}/impact?action=REVOKE | Aggregate affected references only; no auth values/context. |
| POST /operation-configs | Create DRAFT by copying full existing configuration with explicit approved AI binding changes; preserve non-AI sections. |
| POST /operation-configs/{id}/activate | Atomic replace current ACTIVE config with expected-active revision and all gates; does not silently drain old jobs/plans. |
| POST /operation-configs/{id}/rollback | Create a newer DRAFT copying an eligible historical config; caller still validates/tests/activates it. Never reactivates a retired row. |
| POST /reindexes | 202; exact source manifest, provider/space, quota-policy ID and expected hashes; no raw URLs or source bodies. |
| GET /indexes | Paginated space/corpus/lifecycle/usability metadata and build/reuse counts; no vectors/text. |
| GET /indexes/{id}/sources | Paginated source IDs/checksums/chunk counts/status; no private bodies. |
| GET /indexes/{id} | Sanitized scope, coverage, hashes and validation state. No vectors/private text. |
| POST /indexes/{id}/validate | Explicit completeness/quality acceptance -> AVAILABLE; separate from operation activation. |

### Exact Admin read contracts

All responses use one REPEATABLE READ READ ONLY transaction for current account/role,
ACTIVE config, referenced provider/key/check/index states and policy heads. GET performs
no external HTTP, activation, domain DB writes or receipt creation. Return read_at and
snapshot_ref {operation_epoch, catalog_epoch, policy_epoch}; this is an observation,
not a lease. Routing remains the unique ACTIVE operation_configs row.

| Resource | Required safe projection and empty/failure behavior |
|---|---|
| /readiness | control_plane_ready, can_create_provider_draft, can_queue_live_test, can_activate_ai and separate blockers/refs. Missing bootstrap is BLOCKED, not a fake eligible AI configuration. |
| /policies/current | Environment; exact security and TEST/EXECUTION/INGESTION budget refs or null; signature/validity/revocation state and epochs. Operator-controlled fields are read-only. |
| /operation-configs/current | {current: projection or null, state: ACTIVE or NO_ACTIVE_CONFIG, snapshot_ref}. No ACTIVE config is 200/null; database/read failure is 503, never a fabricated empty state. ETag operation-head:<operation_epoch>. |
| /operation-configs and /{id} | ID/version/status, creation/reason, fingerprint, named provider/check/index/budget refs, current usability/blockers and item ETag. No unrestricted settings/context/credential JSON. Unknown ID -> 404; retired history is readable, not active. |
| /indexes and /{id} | Index ID/version/state, space/corpus hashes, source/chunk/reused/new/missing counts, lineage/equivalence refs and validation/current source eligibility. AVAILABLE and usable are separate fields. |
| /{id}/ai-readiness | ready_for_activation, ready_for_new_work; gates PASS/BLOCKED/NOT_RUN/NOT_APPLICABLE, reason codes, pinned refs vs current guards. A missing live check is never filled by a GET. |
| Impact resources | Action/target hash, expected ACTIVE config, policy/catalog/operation epochs, observed queued/running and DRAFT/ACTIVE-plan impact counts by reason, read_at/expiry and integrity-protected confirmation token. No learner IDs, raw contexts or answer keys. |

Lists accept limit=1..100 (default 25), opaque next_cursor and validated enum/UUID filters:
config status; index state/embedding_space_id; provider purpose/state. Sort immutable
created_at DESC, id DESC; cursor pins first-page high-water mark, filters and catalog_epoch.
Reject expired/changed epoch/filter with 409 pagination_snapshot_expired; malformed input
is 422. Pages are internally consistent, not a durable cross-request snapshot. Refresh
when catalog changes; ordinary learner answers do not increment catalog_epoch merely to
invalidate configuration history. Match the /current route before UUID routes.

Guarded mutations increment catalog/operation counters under policy-fence ordering.
operation_epoch increases for every activation/retirement, even no-active -> active ->
no-active, preventing ABA. Counters carry no competing active-config pointer.

Impact previews do not lock jobs/plans during operator reading. Mutation validates the
confirmation token, target and epochs, then recomputes eligibility/impact under the
exclusive policy fence. The body includes acknowledged maximum impact counts. Greater
impact, changed dependency, expired token or If-Match mismatch yields 409 impact_changed/
config_version_conflict with no mutation and requires a new preview. Lesser counts may
proceed within explicit acknowledgment. A successful receipt replay precedes these
current lifecycle checks, never repeats activation, and requires current authorization.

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
  "security_policy_ref": {"id": "<registered-policy-id>", "version": 1, "sha256": "<registered-hash>", "environment": "<deployment-environment>"},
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
429 admin_test_quota_exceeded; 503 policy_bootstrap_required/policy_unavailable/provider_test_budget_unconfigured/
key_unavailable/provider_unavailable. Do not return SDK errors or upstream bodies.

## Exact policy references and independent bootstrap

Standalone operator registries, NOT operation_configs, are bootstrap authority. This
replaces the earlier disabled-AI operation-config proposal. No eligible AI config,
learner goal, framework, corpus/index, LangGraph run or other verified provider is
required to test one DRAFT generation OR embedding candidate independently.

| Reference | Authority and persistence | Admission/revocation semantics |
|---|---|---|
| security_policy_ref | {id, version, sha256, environment}; FK ai_security_policies, immutable signed canonical document; operator-controlled. Provider pins it, jobs/checks copy it. | AVAILABLE, signature/schema/environment/time valid; intersect pinned rules with CURRENT security guard. Revoked ref blocks unfinished work; never replace its pin with latest. |
| budget_policy_ref | Same tuple, FK ai_budget_policies, class PROVIDER_TEST/AI_EXECUTION/INGESTION; unit_definition_id and stable accounting scope; operator-controlled. | Pin exact ref; apply min(pinned, current same-class guard, existing applicable operation/ingestion limits). No guard/ref -> no paid execution. |
| operation_config_ref | Existing ID/version/content hash, managed by currently authorized Admin; ai-v2 also has execution-budget FK. | Required for learner AI work, not PROVIDER_TEST. Replacement keeps Phase 8/9A invalidation; cannot enlarge operator rules. |
| live_permit_ref | UUID within a signed budget revision; exact environment/candidate hash/model/purpose, actor scope, evidence class, expiry and max calls/units. | Separate A6 authorization, counted across jobs under quota lock. A URL, key or client feature flag is not a permit; none is minted in this task. |

Canonical documents use strict schema_version, policy_key, monotonic version, sorted
UTF-8 keys/canonical decimal strings where necessary, digest, validity, signing-key ID,
signature and operator provenance. No secrets. Registration does not activate a head;
normal head replacement leaves older nonrevoked versions AVAILABLE for their pins.
Admin/worker cannot sign/import/rewrite these policies, move heads or mint live permits.
Read projections expose neither signing private keys nor KEKs.

A future operator-only local command uses a dedicated restricted login to register,
activate or revoke a signed policy. It verifies against separately mounted trusted
public keys, then atomically writes policy rows/head/audit under exclusive (247,9).
DB checks enforce schema/hash/role/CAS; consumers independently verify signature/hash,
not a submitted verified flag. Operator actions use an operation UUID/request hash in
their scoped immutable audit row as a replay receipt. Audit processor identifies the
authenticated operator login; actor_user_id may be null. No fake Supabase profile is
created. Only narrow operator commands change policy pointers/revocation. Signing
trust is separate from credential KEKs. See the [hot-update protocol](phase9b0a-provider-security.md#operator-managed-hot-policy-updates).

Bootstrap after implementation and any separately required live authorization:

1. Operator registers/activates security + PROVIDER_TEST budget policies independently.
   No Docker rebuild/restart, active provider or AI operation-config publication is needed.
   Missing trust, KEK or policy returns a readiness blocker; admin metadata remains readable.
2. Admin creates one DRAFT candidate with encrypted destination-bound auth and exact
   security ref, without network calls. It need not already be VERIFIED.
3. /test-readiness checks current admin/account, candidate, standalone policies, bounds
   and live permit. The narrow PROVIDER_TEST resolver may use this exact candidate's
   STAGED encrypted credential (or an eligible same-destination USABLE one), never a
   REVOKED value; operational execution cannot use STAGED credentials. No A6 permit means NOT_RUN/BLOCKED. Offline fake evidence is
   SYNTHETIC_CONTRACT, not authentication or live strict-schema verification.
4. POST /tests creates ai_admin_jobs(kind=PROVIDER_TEST, operation_config_id=NULL), exact
   refs and atomic TEST reservation/receipt. It does not call AIService.policy() or
   build_job_context(), and never creates a dummy learner/assessment/AI config.
5. Worker checks lease and standalone pins, calls the authorized adapter with synthetic
   INPUT outside SQL locks, then rechecks refs/usage/finalization/audit. A generation
   probe needs no embedding provider and an embedding probe needs no generation peer.
6. Explicit successful LIVE_COMPATIBILITY evidence plus backend/data-use approval can
   verify the candidate and promote its STAGED credential to USABLE atomically. Fake
   evidence cannot do so. Operational AI activation still requires independently eligible
   generation/embedding bindings and valid business evidence/corpus. The bootstrap probe
   neither satisfies nor bypasses these different business gates.

ai-v2 snapshots pin generation_security_ref, embedding_security_ref and execution_budget_ref
with existing config/provider/check/index refs. Admin jobs pin candidate-security plus
TEST or INGESTION budget refs. Each authorization/finalization checks current guard heads
and revocation under the same fences; audit records actual guard refs/epoch without
rewriting job pins. Wider guards do not widen a pinned job, tighter guards may block it;
no head update reroutes a request. Revoked pins cannot be rescued by a new head. Validity
must cover the execution deadline; missing/unreadable/invalid policy/signature fails
closed without indefinite last-known-good authorization.

Accounting uses stable environment/class/subject and original timestamps across ALL
versions. Changing a policy/head does not reset consumed/reserved/unknown usage. Include
admin jobs, ai_runs and applicable source reservations explicitly under the quota fence.
Reindex/ingestion share ingestion ceilings; generation/query retain operation limits plus
operator ceilings. Incompatible unit changes require reviewed conversion or rejection,
not a fresh empty ledger. Cleanup releases concurrent reservation, not accumulated spend.

A4 provider-bound expert ingestion/index build uses INGESTION policy and an eligible
embedding provider without requiring a fully activated learner-AI config; otherwise a
ready-index activation requirement would form a second cycle. Keep expert, published-
framework, source/license, lease/quota and content-activation guards. Legacy ingestion
semantics remain unchanged; no unreviewed source is admitted to solve readiness.

## Migration and rollback sequence

Future local-only migration batches, after review:

1. A2 adds provider/credential/admin-job and standalone operator-policy tables, indexes,
   RLS, guarded imports/read contracts. No derived-index table is required for bootstrap.
   Provision runtime logins separately; no passwords in migrations. Test key-envelope
   boundary with synthetic secrets, no real Cloud credentials.
2. A2/A3 add nullable typed bindings to operation_configs/ai_runs. Add ai-v2 contract checking,
   lifecycle fences and maintenance compatibility; do not backfill old jobs/configs.
3. A4 adds derived-index/equivalence tables and dual v1/v2 retrieval/finalization support. No source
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

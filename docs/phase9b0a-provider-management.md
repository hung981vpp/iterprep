# Phase 9B.0A - Dynamic AI Provider Management

Status: PROPOSED, DESIGN ONLY. Review is required before implementation.
Audit date: 2026-12-11 (Asia/Saigon).
Baseline: main `bbd655766bf8d092ac224bc227cbcec2d226823a`.
No runtime configuration, secret, dependency, executable migration, Cloud resource or
assessment algorithm is changed by this proposal. No authenticated gateway test ran.

## Review package

- [Database and API contracts](phase9b0a-provider-database-api.md).
- [Security analysis and lifecycle](phase9b0a-provider-security.md).
- [Admin UI proposal and acceptance plan](phase9b0a-provider-admin-tests.md).

The proposal extends the modular FastAPI monolith. LangGraph remains the orchestrator;
Rasch/EAP, Bayes, GACAT, assessment publication, source provenance, expert review,
quota, idempotency, lease protection and deterministic output validation retain ownership.
Provider compatibility testing is not expert approval or proof of semantic correctness.

## Audit of current behavior

| ID | Evidence at baseline | Finding and implication |
|---|---|---|
| A01 | [main.py](../backend/app/main.py#L60), lines 60-63, 110-123; [settings.py](../backend/app/core/settings.py#L33); [ai_worker.py](../scripts/ai_worker.py#L76) | One OpenAI client is constructed from process configuration and shared with AI and RAG; worker does the same. No application-owned provider URL/credential version exists. |
| A02 | [provider.py](../backend/app/agents/provider.py#L33), lines 33-45, 78-152 | The protocol combines embed/generate. Generation uses only responses.parse; embeddings always send dimensions. There is no Chat Completions adapter or negotiated capability record. |
| A03 | [contracts.py](../backend/app/agents/contracts.py#L14), lines 14-47; [service.py](../backend/app/agents/service.py#L34), lines 34-55 | AIPolicy pins model/embedding ID and limits, but the registry check hardcodes openai outside TEST. No exact endpoint/adapter/credential identity is pinned. |
| A04 | [service.py](../backend/app/agents/service.py#L59), lines 59-113, 161-232, 275-357, 484-516 | Receipts, leases, context fingerprints and operation-config revalidation already exist. Preflight/finalize use policy/source/evidence/prerequisite fences. Keep them; add provider pins rather than replacing the graph or service. |
| A05 | [full_business_schema.sql](../supabase/migrations/20261208095400_full_business_schema.sql#L131), lines 131-164; [policy fence](../supabase/migrations/20261210131313_ai_policy_revocation_duplicate_finalization.sql#L1), lines 1-12 | Only one operation config can be ACTIVE globally. Replacing it retires prior policy; queued/running jobs fail validation rather than draining under an old ACTIVE config. This is an intentional existing contract. |
| A06 | [rag/service.py](../backend/app/rag/service.py#L64), lines 64-88, 226-296, 345-407; [pipeline.py](../backend/app/rag/pipeline.py#L22), lines 22-61 | RAG validates registry/dimension, exact source hashes and ACTIVE scope. Chunk UUIDs are derived from source version, chunking version, ordinal and text hash, not embedding identity. Query embedding currently occurs before its registry SQL check. |
| A07 | [schema](../supabase/migrations/20261208095400_full_business_schema.sql#L99), lines 99-118; [invariants](../supabase/migrations/20261208095416_database_invariants.sql#L168), lines 168-179, 565-580 | Embedding registry rows are immutable. ACTIVE/RETIRED source chunks are frozen and currently contain a vector. Reindexing those rows in place would violate accepted invariants. |
| A08 | [settings_routes.dart](../admin_web/lib/features/settings/presentation/settings_routes.dart#L6); [section_route.dart](../admin_web/lib/shared/navigation/section_route.dart#L6) | Settings is a placeholder. Its Admin label does not implement privileged configuration forms, provider tests, credential storage or a settings API. Existing JWT/account/RLS enforcement must back new admin-only routes. |
| A09 | [maintenance](../supabase/migrations/20261210140405_ai_worker_maintenance.sql#L23); [learning/service.py](../backend/app/learning/service.py#L127), lines 127-148 | Cleanup and plan usability compare the exact current operation-config ID/version. Provider-only activation can invalidate existing jobs and learning plans. The UI must show this impact; this phase must not silently change these semantics. |

The installed SDK is pinned to openai 3.66.0, LangGraph 1.3.1 and the existing lock.
The SDK implementation has redirect-following defaults; the wrapper does not override
them. SDK/environment routing is not a validated application policy. New managed
adapters must supply explicit configuration and use the bounded transport described
in the security document; never infer safety from an SDK default.
Some overview statements in docs/architecture.md still describe older preview stages.
This audit uses current code, migrations and Phase 8/9A contracts as authority; it does
not interpret those older statements as permission to remove implemented safeguards.

## Architectural decisions proposed for approval

| Decision | Proposed behavior |
|---|---|
| Separate purposes | A provider revision has purpose GENERATION or EMBEDDING. Bind each independently in a versioned operation config. Same vendor is optional, not assumed. |
| Immutable identity | Provider revisions are append-only payloads. Model, base URL, adapter, request profile, credential version and relevant security-policy version enter a canonical fingerprint. Editing creates another revision. |
| Runtime resolution | A ProviderResolver uses the job's pinned IDs, not current environment variables or a global mutable singleton. API and worker use the same resolver path. |
| Transport separation | GenerationAdapter and EmbeddingAdapter are internal ports. A small facade preserves the existing graph's generate/embed contract. Different instances handle generation and RAG. |
| Protocol adapters | OPENAI_RESPONSES_V1, OPENAI_CHAT_COMPLETIONS_V1 and OPENAI_EMBEDDINGS_V1 are separate, allowlisted implementations. No downloaded plugin/code or arbitrary tools. |
| Explicit capability gates | Test the selected adapter/model/schema, parameter profile, credential and endpoint together. UNKNOWN is not PASS. No protocol downgrade, stripping unsupported fields, client impersonation or implicit provider fallback. |
| Configuration authority | Existing operation_configs stays the single activation authority. Provider VERIFIED means eligible to bind, not globally active. No second competing active-provider pointer. |
| Rollback | Create a newer operation config pointing to still-eligible earlier immutable revisions/index. Never edit historical configs, resurrect revoked keys or hot-swap a running job. |
| Embedding identity | Transport fingerprint and semantic embedding-space fingerprint are different. Credential-only changes can share a space after explicit equivalence approval; equal dimensions/model labels alone cannot. |
| Reindexing | Build a separate immutable derived-vector index over existing citable chunk IDs. Keep ACTIVE source content and source provenance intact. Cut over explicitly after coverage/quality validation. |

```mermaid
flowchart LR
  Admin[Admin Web settings] --> API[Admin API and current DB role check]
  API --> Config[Versioned provider and operation config records]
  API --> Jobs[Bounded admin test or reindex jobs]
  Jobs --> Transport[Validated bounded HTTPS transport]
  Worker[Existing AI worker] --> Pin[Pinned provider resolver]
  Pin --> Gen[Responses or Chat generation adapter]
  Pin --> Emb[Independent embedding adapter]
  Gen --> Transport
  Emb --> Transport
  Worker --> Graph[Existing LangGraph]
  Graph --> Validate[Existing structured and deterministic validation]
  Graph --> RAG[Existing source scope and provenance checks]
  RAG --> Index[Pinned immutable derived vector index]
  Config --> Pin
```

At API/worker composition, inject the resolver even when no provider is active; admin
metadata/configuration endpoints must not require a pre-existing OPENAI_API_KEY.
Execution readiness still fails closed when no eligible binding/KEK/budget exists.
Preserve the worker's explicit --allow-live-provider-cost admission flag. No fake provider
or environment default is selected to make an unconfigured runtime look operational.

The transport has no DB access. LLM output cannot select providers, URLs, credentials,
models, tools, skill IDs, targets or measurement policy. Retrieval documents remain
untrusted data. No learner endpoint gains a provider override.

## Adapter and capability contract

All adapters return the existing Generated(value, usage, request_id) shape and safe
ProviderError taxonomy. The provider-facing question annotation lists are normalized
once into existing option-ID dictionaries; duplicate-ID checks remain. PlanDraft,
ProviderQuestion/QuestionDraft and validate_output remain authoritative. Do not loosen
Pydantic strictness to accommodate a provider.

| Adapter | Fixed relative path | Explicit wire profile | Success required |
|---|---|---|---|
| Responses V1 | responses | instructions/input; text.format JSON schema with strict=true; explicit max_output_tokens; store=false; stream=false; no tools | Completed, not refused/truncated; one allowed structured output validated by Pydantic. |
| Chat Completions V1 | chat/completions | fixed trusted system/user messages; response_format.json_schema strict=true; tested max_completion_tokens or max_tokens profile; store=false; stream=false; no tools | One expected choice, successful stop, no refusal/tool call; content is strict JSON and validates against the same model. |
| Embeddings V1 | embeddings | float encoding, explicit model; tested dimensions mode (explicit or native), bounded batch | Correct count and indices, finite nonzero vectors and exact configured dimensions; space/registry compatibility checked before paid execution. |

Responses and Chat use different structured-output wire fields; a JSON-looking answer
alone does not establish strict-schema support. Official API documentation describes
protocol behavior for OpenAI, not a guarantee for a third-party gateway.
Streaming-only, text-only, JSON-mode-only or tool-call-only endpoints are unsupported
for activation in the first implementation. They require a separately reviewed adapter;
do not implement an opportunistic retry through a different protocol.

The capability record is keyed by provider fingerprint, adapter build version, exact
model label/revision, schema hashes for PLAN/ADJUST and GENERATE as applicable,
credential version, test-suite version, security-policy version and expiry. Store each
capability as PASS / FAIL / UNSUPPORTED / UNKNOWN with sanitized evidence. Capability
validation cannot prove upstream training, retention behavior or physical model identity;
those need a reviewed provider data-use declaration. Preserve reported model/request IDs
as observations, not independent proof of model weights.

Test authentication with a small approved synthetic functional request. A /models list
is optional discovery and never proof that the selected endpoint/schema works. Test
both single and supported batched embeddings. Usage omissions become UNKNOWN usage,
not zero cost. Keep existing bounded retries in one owner; transport retries are zero.
Required limits are the intersection of job policy, provider profile and server hard
caps. No retry can exceed the remaining deadline, lease or reservation.

## Proposed initial gateway

Candidate base URL: https://api.xingchiapi.com/v1. This is a design candidate only.
The operator supplied a provider-issued Codex configuration declaring wire_api=responses
and model_catalog_url=https://api.xingchiapi.com/v1/models. The latest operator instruction
selects `gpt-6-luna` as the sole proposed generation model, superseding the model in the
original client example. Do not silently prepend a vendor/model prefix or substitute an
alias: verify the exact ID before activation. This is not an activated or verified default.
The configuration names `x-openai-actor-authorization`, an authorization-like vendor
header; its value is intentionally
not copied into repository documentation. No live key, activation or paid test budget is
selected. An empty experimental_bearer_token is not a usable credential.

The client label model_provider=OpenAI does not establish the gateway's operator,
upstream model or embedding space. The Codex-specific requires_openai_auth=false controls that client's auth convention;
it does not prove that the application endpoint requires no authentication. Its web_search,
image_generation, goals, sandbox and model-discovery switches are client settings, not
capability attestations for IterPrep or permission to enable LangGraph tools. review_model
is not expert approval. Do not alter Codex configuration while implementing this application.

Add a reviewed XINGCHI_RESPONSES_V1 vendor profile to the generic Responses adapter,
limited to this origin/prefix. It can attach only the specifically approved vendor header
using an encrypted, write-only auth value. The auth profile must explicitly declare whether
bearer credentials are required, optional or prohibited, based on the provider's backend
contract and an authorized probe; do not infer the choice from the empty example. No
arbitrary header map or User-Agent impersonation is allowed. Forward neither this header
nor a generation key to an independent embedding endpoint.

| Requirement | Verified status in this audit | Activation consequence |
|---|---|---|
| HTTPS base/API reachability | Public API root could not be read using the research tool; site landing page contains no usable API spec | Do not infer an outage or functional compatibility from that observation. Runtime TLS/DNS tests still required. |
| Responses for ordinary backend requests | Declared in operator-supplied client configuration; backend behavior UNTESTED | Require an authorized real backend-client test, including strict schemas and parameters. |
| Chat Completions | UNKNOWN; external report says disabled | Keep this adapter unavailable for this gateway until tested. |
| Embeddings, dimensions, batches, stable vector space | UNKNOWN | Configure a separate verified embedding provider if this gateway does not meet the contract. |
| Direct SDK/backend client permission | Provider-issued client profile supplied by operator; direct FastAPI use still unverified; external report describes a coding-client allowlist | Provider approval is a blocker if plain backend use is prohibited. Never spoof Codex/User-Agent, replay browser cookies or bypass access controls. |
| Model identifiers, routing stability, usage and retention | gpt-6-luna selected by latest operator instruction; routing/usage/retention remain UNKNOWN | Operator supplies documented model/policy facts and explicit risk acceptance; no inferred capabilities. |

The external report is dated November 2026 and is not official provider evidence. It
may be stale or wrong. No authenticated models, generation or embeddings request was
made; live capability results are NOT_RUN. Do not label them PASS or UNSUPPORTED based
only on that report.

## Running jobs, replacement and rollback

A new ai-v2 job pins operation-config ID/version, generation and embedding provider
revision/fingerprint, credential-version IDs, capability attestation IDs, embedding
space/index generation, prompt/output schema and current existing context hashes.
No secret or ciphertext enters ai_runs.model_config, receipts or trace.

Claim, preflight, every external-call authorization and finalize resolve the same pins.
A cache may accelerate immutable lookup but cannot authorize a revoked version. Preserve
lease/deadline checks and existing fences. No DB transaction/advisory lock spans HTTP.
Preflight commit is the authorization linearization point; retirement after that point
cannot guarantee that an already-authorized request never reaches the provider. Finalize
rechecks revocation before publishing a business result.

Default replacement semantics remain Phase 8/9A: retiring/replacing the current operation
config invalidates older unfinished jobs and may make existing plans unusable. Show
impact counts before activation and use existing learning recovery. Do not silently
introduce draining, change the single-ACTIVE invariant or bypass plan usability. Preserve
historical terminal results; current usability is a separate assessment. Graceful draining
would require its own contract review.

Legacy ai-v1 snapshots remain a separate exact adapter path. Do not backfill endpoint,
secret or provider attestations into old jobs. An operator must register/attest a legacy
transport identity if it is to keep executing; if it cannot be proven, retain history
and terminate unfinished work with an explicit readiness/recovery reason. Never relabel
old jobs as having tested dynamic-provider provenance.

## Review gates before implementation

Approve the proposed schema/role boundary, bounded transport/DNS-pinning implementation
approach, provider-independent admin test budget, encrypted-key bootstrap/backup ownership,
unchanged fail-on-operation-replacement semantics, and separate derived-index migration.
Confirm the gateway permits the intended backend use and define its data-use approval.
The declared generation model is recorded as a candidate; credentials, embedding model,
monetary budgets and operational thresholds are not filled with defaults. Missing decisions block activation, not documentation review.

No dependency install or code test is claimed for this design. Implementation acceptance
is specified separately; live provider/R2 tests, schema/RLS tests and deployment are NOT_RUN.

## External references consulted

- [OpenAI migration: wire-format differences](https://developers.openai.com/api/docs/guides/migrate-to-responses.md).
- [OpenAI structured outputs: schema and refusal behavior](https://developers.openai.com/api/docs/guides/structured-outputs.md).
- [OpenAI embeddings](https://developers.openai.com/api/docs/guides/embeddings.md).
- [Gateway landing page](https://xingchiapi.com/).
- [Unverified third-party gateway report](https://numowl.com/en/xingchi-api-checkin-en/).
- [OWASP SSRF prevention](https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html).
- [OWASP secrets management](https://cheatsheetseries.owasp.org/cheatsheets/Secrets_Management_Cheat_Sheet.html).

These references were read for design, not substituted for runtime capability tests.

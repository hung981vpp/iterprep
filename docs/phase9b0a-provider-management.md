# Phase 9B.0A - Dynamic AI Provider Management

Status: PROPOSED, DESIGN ONLY. Review is required before implementation.
Audit date: 2026-12-11 (Asia/Saigon).
Baseline: main `bbd655766bf8d092ac224bc227cbcec2d226823a`.
No runtime configuration, secret, dependency, executable migration, Cloud resource or
assessment algorithm is changed by this proposal. No authenticated gateway test ran.
Follow-up revises reviewed HEAD `28022f593fbc4861268c9512867623e37789a7a9`; all changes
remain proposed documentation, not an implementation authorization.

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

## Follow-up review coverage

| Finding | Resolved design contract |
|---|---|
| 1 | [Hot-update protocol](phase9b0a-provider-security.md#operator-managed-hot-policy-updates): signed operator registry/head changes without image rebuild; strict transport floors remain. |
| 2-3 | [Policy/bootstrap contract](phase9b0a-provider-database-api.md#exact-policy-references-and-independent-bootstrap): exact standalone refs, authority, persistence, revocation and DRAFT-only probe admission with no eligible AI config. |
| 4 | [Admin read contracts](phase9b0a-provider-database-api.md#exact-admin-read-contracts): current/history/index/readiness/impact, consistency, pagination and no-active state. |
| 5-6 | [Lifecycle and recovery](#running-jobs-replacement-and-rollback): operation replacement does not retire eligible providers; preserve job invalidation and learner-confirmed recovery. |
| 7 | [Verified reuse](phase9b0a-provider-database-api.md#verified-unchanged-vector-reuse): exact-space/approved-identity proof, stored hashes, lineage and no new provider call for copies. |
| 8 | [A1-A6 milestones](#independent-implementation-review-milestones): distinct reviews, dependencies and stop gates. |
| 9-10 | [Initial candidate](#proposed-initial-gateway) and [evidence classes](#three-distinct-evidence-classes): Xingchi/gpt-6-luna only; live compatibility and semantic quality remain unverified. |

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
| Rollback | Operation replacement leaves earlier provider revisions VERIFIED unless explicitly retired/revoked; create a newer operation config pointing to still-eligible earlier revisions/index. Never edit historical configs, resurrect revoked keys or hot-swap a running job. |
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

## Operator control plane

Standalone signed security/budget registries are independent of operation_configs.
Operator import/CAS head changes are visible to API/workers without a Docker rebuild
or process restart; app admins have read-only policy access. Current security guards
intersect pinned rules; widening never expands old job permissions, narrowing/revocation
can block work but never changes a pinned target/model/key. Exact refs, authority,
persistence and circular-dependency-free test admission are specified in the
[policy contract](phase9b0a-provider-database-api.md#exact-policy-references-and-independent-bootstrap)
and [hot-update protocol](phase9b0a-provider-security.md#operator-managed-hot-policy-updates).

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

In authorized LIVE_COMPATIBILITY mode, test authentication with small synthetic INPUT
against the actual endpoint; fake CI responses never establish real authentication. A /models list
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

ai-v2 pins operation-config ID/version/hash, both provider revisions/fingerprints and
credential/check IDs, generation/embedding security refs, execution-budget ref,
embedding space/index, schemas/prompts and existing context hashes. No secret/ciphertext
enters snapshots, receipts or traces. Claim, preflight, each external authorization and
finalize use these exact pins plus current restrictive operator guards. Guards may deny
but do not substitute current values into an old job. Preserve lease/deadline/fence/RLS
checks. No DB/advisory lock spans HTTP. Preflight commit is the authorization point;
already-authorized requests cannot be guaranteed retractable, but finalization must
recheck withdrawal before publishing a result.

| Action | Future work and config/provider state | Historical content / recovery |
|---|---|---|
| Replace operation C1 by C2 | C1 -> RETIRED, C2 -> ACTIVE atomically; unfinished C1 jobs fail exact-current-config validation even if both use provider P1. P1 stays VERIFIED; no credential/index is automatically retired. | Existing plan gates can mark C1 plans unusable. Keep history and use Phase 9A replacement-draft recovery. |
| Explicitly retire provider P1 | P1 -> RETIRED blocks new admission, claim/preflight/call/finalization using P1. No automatic switch/retirement of its operation config; readiness reports that ACTIVE config as blocked. No blanket key revocation (other eligible revisions may share it). | Retirement is future-execution policy, not a declaration that prior approved content is corrupt. Existing operation/goal/source/evidence checks still decide historical draft/confirmed-plan usability; do not introduce a new live-auth requirement for saved content. |
| Revoke a credential or policy / restrict operator guard | Block matching unfinished authorizations/results, release concurrent reservations appropriately and retain incurred/unknown usage. Do not silently swap to a new key/policy/provider. | Preserve published records. Outbound-auth revocation alone does not rewrite historical content; actual content/evidence withdrawal uses its existing explicit guard. It cannot rescue otherwise stale plans. |
| Roll back to earlier behavior | Create C3 DRAFT from the eligible old settings; fresh checks/current policies and consent still apply. Activation retires C2, never reactivates C1. P1 must still be VERIFIED with usable credentials and eligible attestations/index. | Previously failed/expired jobs are not resumed. New work gets new IDs/receipts under C3; plan replacement still needs learner confirmation. |

An old provider is not retired just because it is no longer selected. Explicitly
RETIRED/REVOKED provider rows are not rollback targets; creating a new reviewed revision
is separate from resurrecting one. A revoked credential can never be reused through
rollback/cloning. A new credential requires new tests; a routine fresh check never
overwrites the attestation pinned by an older job.

Historical provenance validation and live EXECUTION readiness are distinct interfaces.
Do not run the live resolver on a previously confirmed plan merely because credentials
expired. Conversely, historical SUCCEEDED does not grant indefinite draft consumption:
all existing exact operation-config, current goal/context, source/evidence, prerequisites
and ownership gates still apply. No change to Phase 4-9A result publication or measurement.

### User-visible consequences

Activation preview shows all affected queued/running jobs and DRAFT/ACTIVE plans, not
only work whose provider label changes. On operation replacement, show the existing
configuration_changed / plan_policy_changed reason and a recovery-required state.
The learner can request a replacement draft under current eligible policy/evidence/
sources for the SAME goal. If fresh assessment/evidence is needed, show that readiness
blocker instead of inventing a personalized plan. Do not force a goal change.

The old plan/history is not deleted or rewritten, nor automatically superseded. A new
plan stays DRAFT until learner confirmation; replacement is atomic under the existing
owner lock, receipt semantics and one-active-plan invariant. Do not carry progress from
withdrawn evidence or incompatible task criteria. Historical successful receipt replays
remain historical outcomes under current authorization, not a second activation or an
ability update. Provider retirement without operation replacement should instead show
new-AI-work unavailable, not falsely claim that every saved learning task was withdrawn.

Legacy ai-v1 retains its separate exact path and existing invalidation checks. Do not
backfill provider/policy facts into historical jobs. If a legacy transport identity
cannot be proven for future execution, fail with explicit readiness/recovery; never
relabel old outputs as dynamically tested.

## Three distinct evidence classes

| Evidence class | What it proves | What it cannot authorize/prove |
|---|---|---|
| SYNTHETIC_CONTRACT | Deterministic fake-provider/HTTP fixtures test adapter mapping, schema validation, SSRF, retries and persistence. No live key, provider or bill. | Cannot mark an operational provider VERIFIED or prove backend access/auth/model/schema support. Fake injection is CI/local TEST only, not a learner/Admin production toggle. |
| LIVE_COMPATIBILITY | A6-authorized bounded real request, using synthetic INPUT, tests the exact endpoint/auth/model/schema/parameters. Recorded with pinned policies, credential/check IDs, expiry and usage-known flags. | Does not prove semantic correctness, physical model identity, privacy promises, calibrated ability or expert approval. A model list/HTTP 200 alone is insufficient. |
| SEMANTIC_QUALITY | Separately designed evaluation with declared dataset provenance, rubric and real independent expert labels where claimed; correctness/relevance/grounding/distractor quality. | Does not replace expert review/release, learner confirmation, assessment eligibility or capability/security gates. No fabricated expert or student results. |

Persist evidence_class and execution environment with each test/result. Synthetic INPUT
sent to a real provider is still LIVE_COMPATIBILITY and may cost money. Verification
of an OPERATIONAL provider needs eligible live evidence plus explicit backend/data-use
approval. This PR runs NONE of these new feature tests; gateway backend/auth/strict
schema remain UNVERIFIED, and embeddings are configured/tested independently.

## Independent implementation review milestones

Each milestone needs its own reviewable PR/acceptance and authorization; no monolithic
implementation, automatic merge, deployment or live testing follows this design update.
A1-A5 can use isolated TEST fixtures and must not activate OPERATIONAL profiles with fake
evidence. Index reads not yet implemented return feature-not-available, not fabricated
empty corpora. New ai-v2 activation stays blocked until all dependent milestones/gates.

| Milestone | Scope and dependencies | Acceptance / stop boundary |
|---|---|---|
| A1 - Secure provider transport and adapters | Typed exact-ref contracts, DNS-bound HTTPS/byte/time/header enforcement, Responses/Chat/embedding adapters and safe vendor profile. Test policies/secrets are injected fixtures; no DB/Admin/runtime routing changes. | Offline golden wire/error/SSRF tests, no hidden retry/fallback or secret leakage; prove transport pinning feasibility. Stop for review; live remains NOT_RUN. |
| A2 - Credentials, configuration schema and Admin APIs | A1 contracts; encrypted provider/credential/admin-job and standalone policy registries, operator import/head rules, budget bootstrap, current/history/readiness/impact DTOs, RLS and dedicated identities. No RAG stubs required for bootstrap. | Local migration/invariant/RLS, idempotency and native control-plane races; no provider/AI config needed for candidate test admission. Queue contract only; unimplemented runtime/index gates stay blocked. No Cloud apply. |
| A3 - Runtime resolver, job pins and Worker integration | A1/A2; inject resolver into API, AI/admin workers; exact security/budget/provider refs, cleanup/leases/quota, legacy/historical-use compatibility. Preserve LangGraph and Phase 8/9A invalidation/recovery. | Fake per-port/job-pin/withdrawal/concurrency regressions with existing assertions; full ai-v2 end-to-end waits for A4; no SQL lock across HTTP. Add ai_runs pins locally; OPERATIONAL activation still needs A4 and live acceptance. |
| A4 - Derived embedding indexes and RAG integration | Approved A1-A3 contracts; derived-index/equivalence schema, verified-vector reuse, ingestion/build admission without learner-AI cycle, dual v1/v2 reads/finalization, corpus/space gates. Add RAG-index FKs when real tables land, not placeholder tables in A2. | Local vector/hash/lineage/coverage/retrieval/native-race tests; unchanged citations/ACTIVE sources. No Cloud reindex or source activation. |
| A5 - Admin Web provider management | A2 read/mutation contracts and A3/A4 readiness; forms, masked keys, independent purposes, tests/history/impact/reindex/recovery states in existing design system. | Flutter analyze/widget/contract/accessibility tests with fake DTOs; no direct browser provider calls or production fake-provider switch. Stop for review. |
| A6 - Authorized live acceptance | Reviewed A1-A5, explicit operator live permit, safe policies, encrypted credentials, bounded budget and approved synthetic payloads. Sole initial generation candidate remains https://api.xingchiapi.com/v1 + gpt-6-luna via Responses. Embeddings independent. | Report actual live auth/schema/usage outcomes, unsupported capabilities and quality-study status separately. No client impersonation. PASS is not automatic production activation, Cloud migration, CD enablement or VPS deployment; those need separate authorization. |

A2 schema changes are additive/provider/control-plane only first; A3/A4 add their own references and
runtime/index guards without a temporary activation bypass. A2 DB publication guards explicitly reject ACTIVE
ai-v2 while A3/A4 support is unavailable, including direct SQL paths; incomplete DRAFT
metadata is not an executable AIPolicy. TEST fixtures may exercise
unfinished integrations, but no API can request TEST mode to bypass production gates.
Existing numerical engines/research history are not rewritten or retuned in any stage.

## Review gates before implementation

Approve the proposed schema/role boundary, bounded transport/DNS-pinning implementation
approach, the exact standalone operator policy/bootstrap contracts, encrypted-key custody,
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

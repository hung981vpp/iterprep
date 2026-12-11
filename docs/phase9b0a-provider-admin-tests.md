# Provider management - Admin UI proposal and acceptance plan

DESIGN ONLY. No Flutter page/widget, test implementation or live-provider evaluation is
included. Backend/runtime implementation must be approved after reviewing this package.

## Admin information architecture

Replace the existing /settings placeholder only for current DB-authorized admins.
Keep Riverpod/GoRouter/Dio and the established feature domain/data/presentation split.
Use the existing Warm Editorial tokens and Be Vietnam Pro exclusively. Do not adopt
the generic font/palette suggestions from a UI skill or redesign other Admin sections.
Keep expert/learner content workflows and their permissions separate.

Proposed subpages:

| Page | Main content | Actions / safeguards |
|---|---|---|
| /settings/ai | Bootstrap policies/readiness and current operation config (including no-active state); two independent Generation and Embeddings summaries, current operation config, readiness and pending changes | No external request on open; clear unconfigured/unsupported/expired/revoked/loading/error states. |
| /settings/ai/providers | Purpose/vendor/version/model/base URL/status table | Filter/paginate; create new revision; inspect masked metadata/history. No saved-secret reveal or automatic model choice. |
| /settings/ai/providers/{id} | Immutable fields, credential configured flag, capability matrix with timestamps/expiry, privacy and backend-access approval | Test explicitly with visible bounded budget; verify; propose operation binding; retire. Failed/unknown required cells disable activation. |
| /settings/ai/operation-configs/{id} | Generation + embedding + exact index/check bindings and a safe diff from current configuration | Save DRAFT, deterministic readiness, impact counts, explicit activate with expected version; rollback creates a new DRAFT. |
| /settings/ai/indexes/{id} | Provider/space identity, scope, coverage/counts/hashes and test results | Preview reindex cost bound, start/resume a scoped build, validate, then propose cutover. No private source-body/vector display. |
| /settings/ai/jobs/{id} | Test/reindex progress, retry/deadline state, usage-known flag and sanitized errors | Bounded polling/cancel where safe; no raw requests, headers or provider output. |

Suggested screen layout:

```text
Settings / AI providers
[Current operation revision] [Readiness] [Audit history]

Generation                           Embeddings
Provider/version/model               Provider/version/model
Responses or Chat profile            Space/dimensions/index coverage
Credential: configured (hidden)       Credential: configured (hidden)
Capabilities: PASS / UNKNOWN          Capabilities: PASS / UNKNOWN
[New revision] [Test]                 [New revision] [Test] [Reindex]

Pending activation
Config diff | affected queued/running job count | affected plan count
[Save DRAFT] [Validate readiness] [Activate after review]
```

The editor separates purpose, canonical base URL, protocol, model, authentication,
limits and provenance. For Xingchi, show Responses and gpt-6-luna as supplied candidate
values, not verified defaults; show a separate allowed vendor-auth profile. The
model_catalog_url is derived/validated rather than an arbitrary browser URL. Discovery
is an explicit server job and never a direct browser request to the gateway.

New secrets are write-only fields: optional reveal applies only to just-entered text;
saved state is a fixed mask/configured label, never the actual value. Clear text after
submit/error recovery/logout and cancel late responses on identity changes using the
existing client epoch mechanism. Do not save keys in preferences, state restoration,
analytics, crash reports, URLs, browser storage or app build defines. The header value
is not placed in public help text. Codex client settings do not replace Supabase admin
authentication, enable agent tools or configure the independent embedding service.

Use visible labels/helper text, inline errors, keyboard focus and semantic labels;
44px targets, readable contrast, reduced motion, text-scale support and 375/768/1024/
1440px layouts. Status must use words/icons as well as color. Keep forms opaque/readable;
liquid-glass effects are not required. Retain drafts safely without retaining secrets.

Activation flow: offline contract evidence -> edit new revision -> separately authorized
LIVE_COMPATIBILITY tests with synthetic INPUT -> inspect capability
and data-use approval -> create operation-config DRAFT -> inspect impact/readiness ->
explicit activation. No automatic activation after a successful test. Show that existing
policy semantics can invalidate old jobs/plans; use current learning recovery, not an
undocumented auto-confirmation. On replayed receipts, refresh current state before
claiming a config is active. Errors never suggest disabling HTTPS or pasting tokens
into a client config. Rollback still runs all current eligibility gates.

```mermaid
stateDiagram-v2
  [*] --> Draft
  Draft --> Testing: Explicit bounded test job
  Testing --> Draft: Failed or unknown capability
  Testing --> Verified: Live compatibility plus backend and data-use approval
  Verified --> OperationDraft: Bind exact generation and embedding revisions
  OperationDraft --> ReadinessBlocked: Missing corpus or stale evidence
  ReadinessBlocked --> OperationDraft: Create corrected revision
  OperationDraft --> ActiveOperation: Explicit activation and atomic audit
  ActiveOperation --> ReplacementDraft: Change or rollback proposal
  ReplacementDraft --> ActiveOperation: Validate and activate newer operation revision
  Verified --> Retired: Explicit provider retirement only
  ActiveOperation --> ExecutionBlocked: Provider or credential becomes unusable
  ExecutionBlocked --> ReplacementDraft: Propose eligible replacement, no automatic switch
```

This is an interaction proposal, not an implemented state machine. Provider rows are
not independently ACTIVE; only operation_configs selects the active binding. Operation
replacement leaves old eligible providers VERIFIED; explicit retirement and credential
revocation are different actions. A config can remain ACTIVE but execution-blocked.

## Read, impact and recovery UI contract

Use the [exact read DTOs](phase9b0a-provider-database-api.md#exact-admin-read-contracts).
An empty current config is an explicit NO_ACTIVE_CONFIG view, not an error or a fake
provider. Read errors are unavailable/retry, never interpreted as empty history. Operator
policy refs/epochs/status are visible and read-only; the Admin cannot edit allowlists or
budget guards. Show POLICY_BOOTSTRAP_REQUIRED and operator setup guidance when missing.

Overview reads current/readiness and the relevant history/index endpoints; do not
combine differing snapshot_ref epochs into one supposedly consistent activation view.
Refresh on stale pagination/catalog epochs. GET and passive model-selection rendering
never call the provider. Incomplete A2/A3 integrations show feature-unavailable, not a
fake successful test or an empty corpus claiming ready status.

Before activation/retirement, present a scoped impact preview with observed action-caused
queued/running-job and DRAFT/ACTIVE-plan counts, reasons and expiry. Separate already-
unusable records from newly affected ones. Bind confirmation to the target, expected
operation head, policy/catalog epochs and acknowledged maximum impact; recompute at
mutation. Changed impact requires a fresh preview/confirmation. Explicitly explain:
operation replacement invalidates old-config unfinished jobs and can stale plans even
when provider names match; it does not automatically retire providers or revoke keys.
Provider retirement alone blocks new AI work, not all saved historical learning content.

Learners retain their existing goal and history. Existing plan_policy_changed or source/
evidence blockers lead to Phase 9A readiness/recovery: request a new draft from current
eligible evidence/sources, or explain why reassessment is needed. Do not auto-confirm,
supersede an active plan or carry invalid progress. Confirmation still uses the owner
lock, receipt semantics and one-active-plan invariant. Historical receipt replay is not
proof of current activation; refresh current/readiness afterward.

## Review-follow-up acceptance cases (all NOT_RUN)

| IDs | Required cases and observations |
|---|---|
| POLICY-01..04 | Signed import/CAS head update visible to two running consumers without rebuild/restart; app-admin mutation denied; invalid signatures/versions/environment rejected; pointer/audit rollback and concurrent operator conflict. |
| POLICY-05..08 | Widening never expands old pins; narrowing/revocation blocks the correct target, missing trust/DB/head fails closed, DNS remains bound on each connection, caches do not authorize stale heads. |
| BOOT-01..05 | No eligible AI config/provider exists: policies absent -> zero calls/readiness blocker; standalone policies + DRAFT + A6 permit admit one generation-only OR embedding-only live probe with operation_config_id NULL; no permit -> zero live calls; no fake goal/config/publication. |
| REF-01..04 | Exact ID/version/hash/environment mismatch or revoked/expired ref blocks; same-class guard intersection; version updates cannot reset quota ledger or unknown spend; no pin rewrite on guard change. |
| READ-01..05 | No-active 200/null vs DB-failure 503; all new GETs are read-only/no-network; RR consistency, stable-cursor high-water/epoch rejection, safe projections/no context/key/vector leakage. |
| IMPACT-01..03 | Changes after preview recomputed under fence; larger-than-acknowledged/stale structural state -> 409/no mutation; successful idempotent replay precedes expired preview checks with current authorization. |
| LIFE-01..04 | C1->C2 leaves P1 VERIFIED; exact C1 jobs fail and plan recovery stays Phase 9A; provider retirement does not switch configs or blanket-revoke shared keys; C3 rollback only uses currently eligible refs, never resurrects revoked credentials or failed jobs. |
| REUSE-01..05 | Direct same-space index reuse and exact vector copies preserve lineage/hash/usage with zero new provider calls; false equivalence or unclear compromise blocks; only changed/missing chunks embed; COPY_ONLY never invokes fallback; source/equivalence withdrawal and concurrent insert/cutover are native-controlled races. |
| EVIDENCE-01..03 | Fake CONTRACT_PASS cannot verify OPERATIONAL provider; synthetic input sent to real service is LIVE_COMPATIBILITY and charged/bounded; live compatibility does not grant semantic/expert approval or ability writes. |
| STAGE-01..03 | A1-A5 have no automatic live use or operational activation with fake evidence; additive schema gates reject premature ACTIVE ai-v2 even via SQL; A6 needs separate explicit scoped authorization and does not authorize production/CD/Cloud rollout. |

## Acceptance test plan (all new tests NOT_RUN)

Use isolated fixtures, synthetic credentials/corpora and deterministic fake HTTP
providers. No CI key, production data, live billable service or real learner record.
Existing Phase 3-9A assertions remain unchanged. Tables below define observable outcomes;
implementation must provide traceable test names/results for each ID.

| IDs | Test family | Required evidence |
|---|---|---|
| AUTH-01..06 | Anonymous, learner, expert, locked admin, revoked admin, JWT with stale/user-editable role | 401/403; no secret/config read or paid call. API and direct DB role tests, not just hidden buttons. |
| AUTH-07..09 | Wrong admin-job ownership/scope; learner provider override; direct client DB access | IDOR denied, unknown learner fields rejected, no new private-table access for anon/authenticated/service_role. |
| KEY-01..04 | Encryption round trip; bit/tag tampering; changed AAD/provider/purpose/destination; wrong/missing KEK | Correct restore only with exact authenticated identity; all invalid cases fail without outbound request or plaintext persistence. |
| KEY-05..08 | Rotation/rewrap; key reuse to another host; duplicate secret write; staged secret cleanup | New credential ID on rotation, no identity change on DEK rewrap, cross-destination reuse blocked, safe idempotent replay and bounded orphan retention. |
| KEY-09..12 | Bad secret input, Pydantic error, SDK/APM logs, frontend storage/reveal | Canary values absent from responses/errors/logs/receipts/audit/storage; fixed mask never accepted as an input key; correct authorization still required for replay. |
| NET-01..06 | HTTP, invalid TLS, userinfo/query/path confusion, IP literals/encodings, internal IPv4/IPv6/mapped addresses | All blocked before credential transmission; no metadata or internal-network request. |
| NET-07..10 | DNS rebinding/mixed answers, changed reconnect target, same/cross-host redirects, ambient proxy | Actual peer stays approved with correct SNI or connection fails. No redirected/retried credential leakage, no trust_env/SDK routing override. |
| NET-11..14 | Oversized headers/body, decompression bomb, stalled/slow trickle, malformed/huge JSON | Enforced byte/parse/time/cancellation/concurrency limits; provider errors sanitized and quota remains consistent. |
| CAP-01..05 | Responses/Chat exact wire contracts, unsupported endpoint, JSON-only mode, ignored schema, schema keyword incompatibility | Correct endpoint-specific fields, same strict internal models. Fail/unknown cannot activate; no stripping required flags or auto protocol fallback. |
| CAP-06..09 | Truncation/refusal/tool call/SSE-only response, unknown model, parameter errors, missing usage | Normalized non-success; bounded policy retry only; usage UNKNOWN not zero; client feature flags never become capabilities. |
| CAP-10..13 | Synthetic models listing, credential change, vendor header, transport fingerprint | Listing does not imply generation/embedding support; changes invalidate checks; approved header goes only to its destination and is masked; ordinary backend use must be permitted. |
| PIN-01..04 | Create/claim/preflight/restore with changed provider, credential, check, security policy or model | Mismatch blocked, no current/default-provider lookup to rescue a pinned job. Expiry must cover the job deadline. |
| PIN-05..08 | Config replacement before preflight, during HTTP, before finalization; retirement after committed success | Zero calls when invalid before authorization; stale result rejected when withdrawal wins; immutable history when success commits first. Controlled native PostgreSQL interleavings. |
| PIN-09..11 | Same key/body after lifecycle change, different body/header, concurrent activation | Historical safe receipt replays under current authorization; conflict for changed request; exactly one activation/audit, no duplicate business result. |
| PIN-12..14 | Locked/revoked worker owner, crash/lease recovery, finalizer/audit failure | Stale worker blocked; atomic rollback and reservation cleanup; no lock held across external requests. |
| EMB-01..05 | Wrong count/indices/dimension/non-finite/zero vectors; explicit/native dimensions profiles | Rejected before indexing/querying; only a tested profile may omit dimensions; no mixed vectors accepted. |
| EMB-06..09 | Same dimensions but different basis; key-only approved equivalence; unknown legacy provenance; cross-purpose credentials | Basis mismatch requires reindex, approved equivalent basis may reuse, no guessed backfill, no generation header/key forwarded to embeddings. |
| IDX-01..05 | Partial/corrupt index, duplicate/replayed reindex, source withdrawn mid-build, missing coverage, concurrent completion | No premature READY/AVAILABLE; immutable exact manifest; leases/idempotency and consistent source-fence behavior. |
| IDX-06..09 | Cutover/rollback, new sources after corpus pin, old citations, v1/v2 retrieval/finalization | Explicit version routing, no silent corpus expansion, original chunk/source identities preserved; v2 validates derived index rather than legacy vector column. |
| IDX-10..11 | New embedding similarity scale, pgvector index selection | Retrieval relevance policy reviewed per new space (no copied threshold assumption); EXPLAIN on representative local data; correct index/filter or safe exact scan. |
| QUOTA-01..05 | Concurrent tests/reindexes/ingestion/generation; rolling-window exhaustion; retry; crash-unknown usage; missing bootstrap budget | No overspend via a new table, no unbounded reservation, no false zero usage, no calls without approved budget. Native multi-connection tests. |
| GRAPH-01..04 | Fake provider PLAN/GENERATE/ADJUST, invalid grounding, missing provider/source, exhausted retries | Existing LangGraph nodes, validation, provenance, fallback and expert review behave unchanged. No ability/posterior/parameter mutation. |
| UI-01..06 | Keyboard/semantics/responsive/text-scale/reduced-motion; role logout mid-request; mask clearing; activation conflict; stale test; unsupported embedding | Widget tests and reviewed screenshots; no secret retention, no false green status, independent purpose controls and recoverable errors. |
| MIG-01..04 | Upgrade old fixtures, no historical backfill, downgrade with referenced v2 rows, recovery key/DB backup | Legacy snapshots preserved; explicit compatibility/readiness; no destructive rollback or claimed decryption without keys. |

Expected information-source tests must distinguish schema support, source grounding,
semantic quality and provider data-use approval. Synthetic contract verification, live compatibility and semantic quality use separate
evidence classes; none substitutes for the other. Synthetic output is not real AI quality. The new index must pass coverage and retrieval relevance
fixtures before availability; no production similarity threshold is invented.

## Native concurrency interleavings required

Use multiple real PostgreSQL connections with barriers/explicit lock ordering, not
random threads or PGlite as a substitute. Test provider/config/key/index withdrawal vs
preflight/finalization in both commit orders. Block a fake external call and prove that
retirement can commit while HTTP is in flight. Test two activations with the same
expected current config, duplicate test/reindex claims and rollback on audit failure.
Exercise existing source/evidence/prerequisite fences and quota locks to detect inversion.

## Review milestones

The [A1-A6 scope/dependency/stop matrix](phase9b0a-provider-management.md#independent-implementation-review-milestones)
is the implementation plan. Each milestone has its own review boundary. Do not combine
transport, credentials, runtime pins, indexes, Admin UI and live acceptance into one PR.
A6 is not implicitly authorized by accepting A1-A5, this design or the supplied client
configuration. All new acceptance cases remain NOT_RUN here.

## Future verification commands and evidence

After implementation approval: full backend pytest, Ruff check/format, database/RLS
invariants, native PostgreSQL concurrency, Admin Flutter analyze/widget tests and existing
mobile/assessment/research smoke regression checks appropriate to changed interfaces.
Keep fake-network tests deterministic and offline. Capture tested commit, dependency
pins, schema hashes, sanitized requests, capability matrices, usage-known flags, native
interleavings and observed PASS/FAIL/SKIP counts. Do not weaken Phase 4-9A assertions.

Live smoke is a separate opt-in operation requiring a provider-approved backend-client
contract, configured encrypted credentials, explicit budget, synthetic input and safe
network policy. It must cover exact selected model/protocol/schema and independent
embeddings. No live PASS is reported from a fake provider or from the supplied Codex
configuration. Never spoof clients to pass the gateway's access control.

## Review-stage evidence and implementation gates

This phase delivers source audit + design documents only. Static link/schema-example/
diff checks can be performed without implementing or running the proposed features.
Runtime adapters, encrypted credential storage, schema/RLS migrations, capability tests,
Admin widgets, reindex jobs, live OpenAI/Xingchi/R2 and deployment are NOT_IMPLEMENTED /
NOT_RUN by this task. Existing baseline test counts are not new feature test results.

Before coding, review these decisions:

1. Single activation authority and unchanged policy-replacement impact on jobs/plans.
2. Exact vendor/auth profile for supplied Xingchi settings and permission for backend
   use; gpt-6-luna is a declared candidate, embeddings still unverified.
3. Operator-owned endpoint allowlist, DNS-bound transport and tested hard ceilings.
4. KEK custody/backup/rotation and minimum dedicated runtime roles.
5. Derived index tables/dual retrieval, corpus scope and reindex budget accounting.
6. Provider-independent admin test budget, capability expiry and data-use approval.

No production values, model quality claims, calibration, framework or expert approval
are created. Stop at design review; implementation is a separate authorized task.

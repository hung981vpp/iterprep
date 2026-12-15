# A4: Derived embedding indexes and managed RAG

Review scope: versioned derived vectors, semantic contracts/equivalence, independent
build/ingestion admission, worker/call accounting, immutable runtime index pins and
separate ai-v1/ai-v2 retrieval paths. A5 UI and A6 compatibility/activation remain out
of scope. No Cloud migration, live request, reindex, deployment or CD change ran.

## Content and representation

Source versions/chunks, citation IDs, locators, text hashes and existing source vectors
are preserved. `rag_indexes` identifies one immutable space/corpus generation;
`rag_index_sources` pins source checksum, ordered chunk manifest, chunking and scope
hashes/counts. `rag_chunk_embeddings` stores derived vectors, their original producer,
check, policy, production time, call and optional copying/equivalence lineage. These
four new tables include `embedding_space_equivalences`; each has RLS, restricted
functions and indexed foreign keys. They do not duplicate source text or learner data.

`VECTOR_FP32_LE_V1` hashes a uint32 little-endian dimension followed by the actual
stored float32 components. Conversion rejects overflow, NaN/infinity and vectors that
become zero after conversion. No normalization, clipping or dimension conversion is
performed. Python/SQL hash parity is tested, including signed zero and subnormals.
Legacy vector validation is unchanged. A1 validates new embedding wire outputs first;
A4 independently checks the persisted representation and hash.

A semantic-space contract explicitly identifies route/model/tokenizer revision,
document/query preprocessing, task pairing, dimensions, normalization, numeric
representation and distance, plus provenance. The immutable registry hash includes its
identity and entire configuration. Unknown historical registries are not backfilled.
Equal model names or dimensions, or a successful numeric probe, prove no equivalence.

## Equivalence and reuse

Only the separate policy-operator capability can register a space or attest an exact,
scoped IDENTITY equivalence with validity/evidence. A current Admin separately accepts
that record. The operator can irreversibly revoke it. Both commands use policy/source
fences, CAS epochs and atomic safe audit. Operator attestation is a provenance assertion,
not a claim that this task conducted real semantic validation. Test evidence is labeled
SYNTHETIC. No automatic equivalence heuristic is installed.

Build preview classifies each exact chunk COPY_VERIFIED or EMBED_REQUIRED; a blocked
copy-only request fails explicitly. Copy checks original source/checksum/text/locator,
chunking/scope manifest, space/equivalence, vector bytes and unwithdrawn producer/check/
policy provenance. An old provider may be RETIRED while its historical vectors remain
eligible. Revoked credentials/security or unclear integrity invalidate lineage; no
assumption of an auth-only compromise is made. Unknown legacy vectors require fresh
embedding and cannot be relabeled. Original producer/check/time/usage and the exact
finished INGESTION call are retained.

A4 deliberately supports **one copy edge only** (original producer A -> copy B).
B -> C reuse is rejected even if a B/C equivalence is accepted; it must use the
original A with a direct accepted proof or request fresh embeddings. This bounded
contract prevents discarding A/B dependencies. Both original and copied records must
retain identical vector/text hashes, bytes, producer/check/call/policy IDs and time;
the successful copy job and original AVAILABLE index are revalidated. Every required
copy proof is checked for current acceptance, validity interval, immutable registry
hashes and environment at both preview and use. Revoking A/B invalidates B; a B/C
proof cannot bypass it. Policies authorizing the original call are checked at its
production time and for current integrity revocation; mere expiry of historical
execution authority does not retroactively fabricate an invalid production time.

COPY_ONLY reserves zero new paid calls and never embeds. Mixed builds reserve only
bounded required embedding batches. The same AVAILABLE index can be referenced by a
new compatible query-provider revision without rebuilding its corpus. Query provider
eligibility and live checks are independent of the index's original producer.

## Lifecycle and independent admission

```mermaid
stateDiagram-v2
    [*] --> BUILDING: exact manifest and ingestion quota admitted
    BUILDING --> READY: all batches and hashes verified
    BUILDING --> FAILED: invalid source, execution or expired unknown attempt
    BUILDING --> REVOKED: explicit withdrawal
    READY --> AVAILABLE: explicit Admin retrieval-quality acceptance
    READY --> REVOKED
    AVAILABLE --> REVOKED
```

READY/AVAILABLE vectors and membership are immutable. READY is not queryable by
managed learner execution. AVAILABLE is not operation activation, semantic provider
approval or permission to use synthetic evidence operationally. Source withdrawal
immediately makes affected corpus unusable; immutable rows/history remain stored.

REINDEX uses the existing `ai_admin_jobs`, with typed index/build metadata. It does
not use a fake learner goal or ACTIVE AI operation config. Signed INGESTION guards
and exact scoped permits are mandatory before embedding calls. The versioned unit
BOUNDED_EMBED_BATCH_V1 is one request of at most min(provider limit,128) chunks; each
chunk is bounded by its source parser. It is not a currency/token conversion. Original,
admission-time and current budgets/deadlines are intersected; reservations remain
charged across head replacement, failure, cancellation and unknown execution. The
shared A3 call ledger enforces environment/provider/class concurrency across workers.

A bounded SKIP LOCKED worker claims jobs with a token/deadline. Before each external
call, it commits policy/source/owner/provenance checks, signature verification and
credential decryption. No SQL lock/connection spans HTTP/storage. Before insertion it
rechecks the exact call/lease and current guards. Crash before call authorization may
reclaim; an already authorized unknown invocation is not silently retried. Duplicate
batch persistence cannot create duplicate business rows. Terminal results are immutable.
Maintenance bounds cleanup, including invalid owners, expired grants and unknown calls.

New text/Markdown ingestion is separately admitted under INGESTION policy, with a
server-generated private object key and deterministic pending chunk hashes. It needs
an explicit origin URI and usage/license evidence in this A4 path; it never invents a
source URL. Upload follows quota admission and holds no SQL locks. Worker verifies the
object bytes, populates mandatory legacy vector columns consistently, derives the index
and leaves the source READY, requiring the existing explicit activation. Claim/owner
enumeration and all worker reads exclude new-source jobs until a one-time guarded
upload acknowledgement is committed. A server verifier uses conditional create, then
bounded GET/checksum/content-type/length verification **outside any DB transaction**.
An identical existing object is accepted; conflicting bytes atomically fail the
job/index/source and reject the pending media. An unavailable upload remains QUEUED
and unclaimable for same-key retry, until bounded maintenance expires/cleans it.
Successful or terminal receipt replay has no further storage side effect. Media is
bound to source.media_object_id only at successful build completion, retaining the
existing immutable bound-media guard while allowing a failed pending upload/build to
reject its unbound media.

Maintenance, claim rejection and execution abort use the same pending-source/media
cleanup. Terminal failure releases concurrent capacity without refunding the immutable
historical reservation; no object is deleted. Source activation uses an independently
composed DB service, not legacy OPENAI_API_KEY/provider availability, and checks exact
owner and Expert role for managed sources. Existing ai-v1 file ingestion remains
unchanged. No real R2 operation was performed.

## Runtime and withdrawal

`ExecutionPins` gains exact index/corpus/space and optional equivalence references;
ai_runs/operation_configs gain corresponding typed FKs. No historical pins are
inferred. A managed envelope embeds the unchanged strict graph policy, independent
provider/check/permit refs and A6_REQUIRED status. Shared routing authority remains
operation_configs. A4 supplies a complete draft-binding command; it cannot activate.

ManagedAdmission uses existing owner/context/evidence/prerequisite gates plus private
per-call admission. The existing tn_agents capability performs owned-row locks through
a narrow helper; the new RAG definer receives no UPDATE grant on ai_runs. Lock order is
policy9, source8, evidence5, prerequisite1, quota10, owned run/job rows. Reindex does not
need learner evidence locks. Calls pin exact provider/credential/security/budget/space
and retain their safe usage. Failed results settle accounting separately and propagate;
audit/invariant/lease failures are not converted into successful business results.

DerivedRetrieval embeds through the separately pinned query port and joins only the
exact AVAILABLE derived index and ACTIVE scoped sources. Similarity is exact cosine
with stable chunk-ID tie breaking (no approximate index/filter recall assumption).
Its internal citation includes index/vector/source hashes; the LLM sees only the
existing allowed knowledge fields. Finalization and candidate persistence validate the
same derived citation; learning draft consumption rechecks derived pins. Legacy ai-v1
retrieval, model registry checks, citations and source fences retain their behavior.

```mermaid
sequenceDiagram
    participant A as Admin/expert
    participant D as Guarded PostgreSQL
    participant W as Bounded worker
    participant P as A1 embedding adapter
    A->>D: Preview exact corpus; admit INGESTION reservation
    W->>D: Claim lease; copy verified unchanged vectors
    W->>D: Authorize exact bounded batch and commit
    W->>P: Embed required text outside SQL transaction
    P-->>W: Validated float32 vectors and usage
    W->>D: Recheck policy/source/lease; persist atomically
    W->>D: Full coverage validation -> READY
    A->>D: Explicit retrieval acceptance -> AVAILABLE
    Note over A,D: Operational ai-v2 activation remains blocked until A6
```

## Interfaces

Python modules live in `backend/app/rag/indexes/`: contracts, vectors, service,
operator, worker, resolution, config, pins and runtime. Existing A1 adapters/transport
are reused. No extra dependency or vector database is introduced.

Admin HTTP contracts (all secret-safe, current authorization required):

| Endpoint | Behavior |
|---|---|
| GET /v1/admin/ai/indexes | bounded ID-cursor metadata listing |
| GET /v1/admin/ai/indexes/{id} | exact hashes, state and current usability; no vectors/text |
| GET /v1/admin/ai/indexes/{id}/sources | at most 32 pinned source memberships/checksums |
| POST /v1/admin/ai/reindexes/preview | strict BuildScope; counts, corpus/space hashes; no execution |
| POST /v1/admin/ai/reindexes | BuildRequest + Idempotency-Key; expected corpus hash required |
| GET /v1/admin/ai/reindexes/{id} | safe status/usage-known/call count |
| POST /v1/admin/ai/indexes/{id}/validate | exact SHA, explicit quality reference/retrieval-policy hash |
| POST /v1/admin/ai/index-operation-drafts | exact provider/check/permit/index/budget bindings; DRAFT only |
| POST /v1/knowledge/indexed-sources | expert SourceInput + IngestionBuild; separate quota, no active AI config |

Operator equivalence acceptance uses IndexService and guarded SQL; A5 will present
its UI. Operator registration uses IndexOperator with a separate identity and CAS epoch.
No endpoint exposes vector arrays, ciphertext, raw settings or private object keys.
General corpus/index listing, preview, creation, acceptance and operation drafts require
current Admin authority with tn_operations at both HTTP and guarded SQL boundaries.
The private catalog implementation has no application EXECUTE grant. Expert tn_rag
access is limited to creating an owned pending source with a forced exact corpus and
the owned upload/status commands; it cannot reach arbitrary general reindex management.
Restrictive source/chunk/skill RLS also excludes other owners' managed ingestion rows
from direct tn_rag access, while preserving legacy source visibility.
Workers retain their separate narrowly scoped capability. None is a learner endpoint.
Errors are normalized to index_not_eligible, index_conflict, index_quota_exceeded,
stale_index_lease, forbidden or unavailable. Current receipt replay precedes mutable
source validation for build/ingestion creation. All callers preserve their current
role/account check; different hashes conflict.

The explicit worker entrypoint is `scripts/provider_worker.py --index-builds` with the
existing cost authorization flag and separate key/trust mounts. Maintenance-only needs
no provider calls. No worker daemon starts with FastAPI. All roles created by the A4
migration are NOLOGIN/no-bypass; the existing dedicated worker login is reused without
password provisioning. Do not run these commands on staging without separate authority.

## Execution readiness versus saved content validity

CONFIG, admission, claim, authorization and finalization still require a currently
VERIFIED provider, usable credential and applicable current/pinned execution guards.
A RETIRED provider cannot create a new call. HISTORY_CONFIG is a read-validation path
for saved results/drafts/confirmed plans: it accepts auth-only RETIRED providers with
unchanged immutable configuration and successful historical check, but never REVOKED
provider/credential/security integrity. It verifies original signed security policy at
the check time, rather than demanding today's execution permit/budget/deadline.
It grants no credential access or execution permission. Expected historical
unavailability returns a safe reason without aborting the caller read transaction;
unknown database/invariant failures still propagate.

The current operation config must still be the exact active pinned version. Source,
index, equivalence, assessment evidence, context and prerequisite withdrawal/integrity
guards are preserved. Operation replacement still makes old personalized drafts/plans
unusable and invokes the Phase 9A recovery contract; auth-only provider retirement
alone does not. History is never rewritten. Legacy ai-v1 admission still fails with
ai_provider_unavailable before context/job creation when its provider is absent,
even if an unrelated managed resolver exists. New PLAN/GENERATE/ADJUST calls always
use execution admission, including when reading a still-usable historical plan.

### Learning capability boundary (F04 final follow-up)

Historical consumers use the dedicated STABLE `rag_history_config(config_id)` read
interface under tn_agents or tn_learning and a current, unlocked learner identity.
It validates the exact currently ACTIVE config through the private historical validator
and returns only immutable pin metadata plus the signed security proofs for that
config's generation/embedding providers. It accepts no command, arbitrary policy ID,
lease, credential request or DML input. Budget output is a version/hash reference,
not execution permits/heads. The helper's restricted NOLOGIN/NOBYPASSRLS owner reads
private provenance; it adds no table access or role membership to tn_learning.

Python historical validation consumes those bound proofs directly. It never calls
rag_ai or the generic rag_policy lookup through tn_learning. Those existing runtime
and policy grants stay unchanged; credential and call-ledger access remain forbidden.
Execution validation still uses the original Agent-only runtime path. Unknown or
ineligible historical configs return unavailable without aborting a read transaction.

Native tests use the real tn_learning_api/tn_agents_api identities and read-only
transactions, reject runtime/credential/ledger access, and recheck learner/account
revocation. They exercise the guarded unavailable-config path and verify no job,
reservation or audit mutation. The existing A6 activation guard remains enabled and
rejects privileged ACTIVE inserts. This is role-boundary evidence, not a positive
ACTIVE ai-v2 end-to-end or live acceptance claim; those remain NOT_RUN until A6.

## Verification limits and rollback

The final Draft PR records exact source SHA, actual local tests and CI, including native
PostgreSQL controlled interleavings. PGlite does not prove concurrency. Full regression
retains prior engine/learning/transport assertions. The A2 no-index and A3 one-ledger
assertions run at their own frozen upgrade boundaries; final schema has 46 RLS tables.

Synthetic composition tests exercise LangGraph + pinned purpose ports + derived
retrieval/citations. Database tests exercise real index build/reuse/withdrawal/ingestion
and fail-closed activation. A complete positive ACTIVE ai-v2 database session was NOT_RUN:
the A6 activation gate is deliberately retained, not disabled even in local tests.
Live compatibility, semantic quality, Cloud/R2 and production throughput are NOT_RUN.
This limitation must not be represented as a fully accepted operational integration.

Rollback means stop optional index execution and retain additive history/tables/refs.
Keep ai-v1 routing/old vectors; no source/chunk/vector rewrite or reset is necessary.
Do not erase paid-call history or retry unknown invocations. Older binaries must not
consume managed jobs/configs. A6 must review remaining positive operational integration,
live provider/check semantics and accepted retrieval-quality evidence before enabling.

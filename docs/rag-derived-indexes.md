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
embedding and cannot be relabeled. Original producer/check/time/usage is retained.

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
and leaves the source READY, requiring the existing explicit activation. Existing
ai-v1 file ingestion remains unchanged. Failed upload can retry the same receipt/key;
expiry cleanup bounds its reservation. No real R2 operation was performed.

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

Admin/expert HTTP contracts (all secret-safe, current authorization required):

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
Preview may return metadata for an authorized expert only; it is not a learner endpoint.
Errors are normalized to index_not_eligible, index_conflict, index_quota_exceeded,
stale_index_lease, forbidden or unavailable. Current receipt replay precedes mutable
source validation for build/ingestion creation. All callers preserve their current
role/account check; different hashes conflict.

The explicit worker entrypoint is `scripts/provider_worker.py --index-builds` with the
existing cost authorization flag and separate key/trust mounts. Maintenance-only needs
no provider calls. No worker daemon starts with FastAPI. All roles created by the A4
migration are NOLOGIN/no-bypass; the existing dedicated worker login is reused without
password provisioning. Do not run these commands on staging without separate authority.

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

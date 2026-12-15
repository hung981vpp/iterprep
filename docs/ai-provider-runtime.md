# A3 - Runtime resolver and provider-test worker

A3 implementation scope: exact resolver/contracts/facade, server-owned execution pins,
independent leased PROVIDER_TEST worker, shared managed-call resource ledger, private
capabilities, API/legacy-worker composition and regression tests. No A4 index/RAG routing,
A5 UI, A6 live acceptance, Cloud apply, VPS/CD mutation or automatic daemon startup.
The optimized CI workflow merged from PR #17 is unchanged.

## Resolution and execution identity

ProviderResolver consumes exact admitted provider ID/version/canonical SHA, credential
UUID/AAD, pinned security and original/current guard references. It checks canonical
bytes (not lossy JSON number reserialization), signatures/current trust/environment,
provider state, schema/suite identity, unit contract and current bounds before decrypting.
Unknown/malformed bindings fail closed. No latest-provider lookup, protocol downgrade,
ambient model/credential substitution or emergency last-known-good permission exists.

The factory uses the reviewed A1 Responses, Xingchi Responses, Chat Completions and
OpenAI embedding adapters and SecureTransport unchanged: DNS-bound HTTPS/TLS, actual
peer checks, no ambient proxies/redirects, credential/header isolation, strict output,
float32 checks, bounded reads/writes/parse and no hidden transport retries.

ExecutionPins and JobLease are strict frozen nonsecret contracts. ai_runs has nullable
provider/credential-check/budget bindings and immutable provider_execution_pins; old
rows stay NULL. No historical pins are invented. PinnedProviderFacade implements the
existing graph Provider port with independent generation/embedding bindings, model/
dimension/ref/budget checks and per-call admission/settlement hooks. Pure synthetic
fixtures test this port; production learner-v2 admission is deliberately unavailable
until the actual A4 index/source contract exists. There are no placeholder index tables.

API and existing ai_worker.py inject the same resolver. ai-v1 retains its explicit
legacy provider, policy/context checks, quotas, graph, retrieval, validation, publication
and plan recovery behavior. It is not relabeled as dynamically verified. Managed-v2
pins cannot fall back to the legacy .env client. Active ai-v2, insertion of v2 learner
runs and full v2 RAG execution remain blocked; A4 must add the real index validation
before those guards can be changed in its separate review. A6 live eligibility is also
still required. No assessment/diagnosis/learning algorithms are modified.

An embedding probe maps the immutable text-key embedding registry ID to a namespaced
UUID representation, hashing its exact ID/provider/model/dimensions/config. This is
only identity for the existing registry during a probe, never semantic-space equivalence,
quality approval or permission to reuse vectors. Different registry IDs cannot be
inferred equivalent from model names/dimensions. No vectors are persisted by probes.

## Bounded standalone probes

Admin TestRequest adds optional probe_kind: PLAN, GENERATE, EMBEDDING_SINGLE or
EMBEDDING_BATCH. Omission preserves old request/receipt identity; AUTO_V1 resolves to
PLAN for generation or a single embedding. The server pins suite
iterprep-provider-probe-v1 and the actual output-schema hash at new admission.
Schema/job metadata cannot change after creation. Old A2 queued intents with no schema
pin are rejected/cleaned, not backfilled. Existing successful receipts replay under
current authorization even after job/credential state changes.

Execution recognizes only the explicitly operator-authorized unit definition
BOUNDED_PROVIDER_PROBE_V1: one fixed synthetic request, at most 512 generation output
tokens or two short embedding texts, subject to tighter signed resource/deadline limits.
It is a versioned technical request reservation, not a currency/token-price conversion.
Arbitrary/legacy unit labels cannot authorize paid execution. The operator must issue
an appropriate signed grant; no grant/unit conversion/default monetary budget is minted.
A2 cumulative admitted-call/unit and rolling-window reservations continue across
revisions, cancellation, expiry and unknown execution; no authorization refund/reset.

Inputs contain only fixed synthetic learning data. Output text/questions/vectors are
discarded; only fixed outcomes, contract/schema hash, bounded numeric usage and A1's
safe optional upstream request ID are stored. No learner context/bank/JWT/source/private
URL is sent. A valid schema-shaped response is an observation, not proof of semantic
quality, backend permission, physical model identity or comprehensive strict-schema
support. Neither fake nor live probe success automatically marks a provider VERIFIED,
promotes credentials, activates an operation config, releases practice or calibrates IRT.
The explicit verify endpoint remains unavailable until A6 acceptance.

The production factory is LIVE_COMPATIBILITY and requires an explicit worker CLI cost
flag plus all signed scoped permit checks. Synthetic factories are injected only by
isolated tests, never environment/Admin/learner switches. They record
SYNTHETIC_CONTRACT/synthetic_contract_only and cannot yield an operational verification.
The authorized job class and actual observed evidence class are distinct; the result
code makes synthetic outcomes explicit. The sole initial generation candidate remains
Xingchi Responses / gpt-6-luna, unverified. Embedding configuration is independent.

## Lifecycle, locks and accounting

```mermaid
stateDiagram-v2
    [*] --> QUEUED: admitted reservation + receipt + schema pins
    QUEUED --> RUNNING: SKIP LOCKED claim / new lease token
    RUNNING --> RUNNING: expired lease, zero authorizations, bounded recovery
    RUNNING --> SUCCEEDED: authorized live observation / guarded finalization
    QUEUED --> FAILED: revoked owner/policy/pins
    RUNNING --> FAILED: provider failure / withdrawn / synthetic / unknown call
    QUEUED --> EXPIRED: deadline
    RUNNING --> EXPIRED: deadline / maintenance
    QUEUED --> CANCELLED: owner cancel
    RUNNING --> CANCELLED: owner cancel
```

Claims are scoped to current Admin owner/environment and use bounded SKIP LOCKED.
Maximum three claims is a technical recovery bound. Authorization is at most one call
per admitted probe. Crash before authorization can reclaim with another token; after
committed authorization, outcome is conservatively unknown and cannot invoke upstream
again. Exactly-once provider invocation is not claimed. Terminal reports and call
identity/history cannot be rewritten or replayed into another result.

Lock order is policy fence (247,9) shared for execution/exclusive for withdrawal,
then quota (247,10), then job/call rows. The authorizer rechecks current account/role,
provider/credential binding, exact original refs, all pinned/admission/current guards,
permit scope and full execution-deadline validity. Python independently checks mounted
signatures/trust and AEAD before authorization commits; failure rolls back its call
record/counter/audit. No transaction or advisory lock spans external HTTP.

```mermaid
sequenceDiagram
    participant W as Provider worker
    participant D as Private guarded SQL
    participant P as A1 adapter/provider
    W->>D: Claim exact job + lease
    D-->>W: Commit nonsecret identity
    W->>D: Authorize / recheck pins + guards + quota
    Note over W,D: Verify signed policies and decrypt inside short transaction
    D-->>W: Commit call reservation + audit
    W->>P: One bounded request outside SQL locks
    Note over D: Retirement/revocation can commit while request is in flight
    P-->>W: Structured result or safe failure
    W->>D: Recheck lease, trust, policy/owner and settle
    D-->>W: Atomic terminal outcome + usage + audit
```

ai_runtime_calls is a private per-authorization ledger, not a duplicate job queue.
It provides the shared environment security-concurrency ceiling across managed call
classes and per-class/subject guards. Admin jobs retain their original admission ledger;
future learner-v2 calls cannot be admitted in A3 without A4's real contract. Legacy
ai-v1 remains under its existing operation quotas, never silently enrolled into a new
unit system. Unknown/in-flight calls retain their slot until bounded deadline/completion,
including cancellation. Cleanup releases concurrency, never historical spend authority.
A3 extends A2 pending-budget counts to include RUNNING jobs, closing a claim-time bypass.

At finalization, withdrawal committed before the publication point rejects the result.
If terminal commit wins, historical output remains immutable; current usability is
separate. Already-authorized HTTP cannot be retroactively recalled. Audits use fixed
reason codes/refs/epochs, not free-form reasons, credentials or raw response/error bodies.
Audit/invariant failure rolls back; it is not disguised as budget exhaustion.

## Capability and operation boundaries

Migration 20261215041037_ai_provider_runtime.sql adds one RLS call ledger, immutable
nullable ai_runs refs, lease/safe-report/schema fields on existing admin jobs and
restricted functions. No login/password is provisioned; runtime login is NOLOGIN until
separately authorized. tn_provider_admin_worker_api may SET only
 tn_provider_admin_worker, with NOINHERIT/NOBYPASSRLS and TLS verify-full validation.
The worker has no table SELECT/UPDATE, learner context or credential browsing authority;
its fixed private functions return owner IDs/counts or exact leased job context only.
The non-login/non-bypass definer owner has explicit RLS and column/table privileges.
Admin tn_operations cannot execute worker functions or reveal ciphertext/plaintext.

Source/goal/evidence/prerequisite fences and existing business services are unchanged.
Standalone admin probes need no assessment/goal/ACTIVE operation config. Bounded owner
enumeration/maintenance cover expiry, locked/revoked Admins, retired policies/providers,
attempt exhaustion and unknown crashed authorizations. Idle polling waits; shutdown
stops new claims and lets bounded active work finish. No daemon is installed/started.

```sh
# Operator setup is separate. Never paste URLs/keys into command arguments or Git.
python scripts/provider_worker.py --maintenance-only
# Execution additionally requires explicit authorized A6 budget/permit + key mounts:
python scripts/provider_worker.py --allow-live-provider-cost
# Optional explicit bounded scheduler loop:
python scripts/provider_worker.py --allow-live-provider-cost --loop --batch-size 20 --concurrency 2 --poll-seconds 2
```

PROVIDER_WORKER_DATABASE_URL is a worker-only dedicated verified-TLS URL; leave empty
on the web API. AI_KEYRING_DIRECTORY/AI_POLICY_TRUST_DIRECTORY retain the separate A2
operator mounts. The web API does not acquire this worker login. OPENAI_API_KEY is not
a dependency of managed probe bootstrap. No live command above ran in this task.

## Verification and handoff

Tests cover exact ports, schema/pin mismatches, independent embedding, caller override
rejection, current guard changes, trust/key failures, lease recovery, safe usage/errors,
no-cost mode, terminal immutability, receipt replay and unchanged legacy graph/ability.
Native cases use explicit quota/withdrawal locks and fake HTTP barriers with independent
PostgreSQL connections; no PGlite claim of concurrency. Database tests cover RLS/grants,
NULL batch/lease rejection, upgrade/history and no placeholder indexes. Full CI retains
all Phase 4-9A and A1/A2 tests, offline real DNS/TLS sockets and research smoke checks.
Exact HEAD/test counts/CI status are supplied in the Draft PR, not inferred from local
native skips or a changing checkout. Live compatibility and semantic quality: NOT_RUN.

Rollback: stop the optional worker, disable new management execution/operations exposure,
retain migration/history/encrypted keys/receipts. Do not downgrade guards, erase call
history, re-run unknown invocations or restore a stale database. A2-only clients cannot
interpret new RUNNING/SUCCEEDED job states; hide that management surface on rollback.
Reindexing, operational v2 admission/activation, provider promotion and Admin UI remain
A4/A6/A5 gates, not implemented features. No Cloud/VPS/R2/CD mutation occurred.


## A3 review follow-up: budget duration and inspection authority

Runtime rejects a job if its immutable deadline exceeds `created_at + deadline_seconds`
of **any** original pinned, admission-time or current budget guard. This conservative
compatibility check uses persisted DB timestamps and the signed duration, not elapsed
host time. A stricter head does not rewrite pins, shorten/extend historical permission,
reset reservations or silently authorize a fresh duration from execution time. SQL
claim/authorization, maintenance and finalization use the same guard; the resolver
independently verifies it before credential decryption. A1 transport stays bounded by
the original job/lease remainder. A compatible tightening can proceed within those
original bounds; incompatible tightening before execution makes zero provider calls.
Tightening during an already-sent request blocks successful finalization, preserving
known/unknown usage and immutable historical terminal results.

INSPECT now requires the explicit call ID returned by AUTHORIZE and a still-AUTHORIZED
ledger row matching exact job, actor, environment, lease, provider and original policy
references, with the same unexpired effective deadline. It rejects missing/foreign
calls, expired/stale leases and terminal history before returning encrypted credential
context. The worker passes that ID through its finalization trust check; the resolver
also validates the returned call identity before decrypting. No new credential-reading
grant, policy change, table or activation bypass is added. Direct SQL and worker tests
exercise denial before authorization, mismatched identities and immutable finalization.


## A4 additive integration

[A4](rag-derived-indexes.md) supplies real index/corpus/equivalence refs, independent
ingestion-class builds and managed per-call admission over the A3 ledger. Provider
tests keep their separate one-call/unit contract and explicitly exclude REINDEX jobs.
API/AI worker inject managed admission; live provider promotion and operational
activation remain blocked until A6. A3 deadlines, authorized INSPECT and A1 transport
security remain enforced.

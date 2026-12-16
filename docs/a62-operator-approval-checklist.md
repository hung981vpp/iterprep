# A6.2 — Explicit operator approval sheet (NOT AUTHORIZED)

Read together with [live acceptance](provider-live-acceptance.md),
[self-hosted Embedding boundary](a62-self-hosted-embedding.md) and
[9B.7 readiness](product-acceptance-readiness.md).
Endpoint selection, owner approval of code or an offline exporter is not permission
to execute requests, import policies, create credentials, promote or activate.

## Separate prerequisites and approvals

All blank/unknown fields block that purpose. Record references, never secret values.
Generation and Embedding may be approved separately; neither inherits the other's cap.

| Required field | Generation proposal | Embedding proposal |
| --- | --- | --- |
| Endpoint / protocol / profile | https://api.xingchiapi.com/v1; OPENAI_RESPONSES_V1; XINGCHI_RESPONSES_V1 | https://laptop-hwungg.taild9f745.ts.net/v1; OPENAI_EMBEDDINGS_V1; STANDARD_V1 |
| Model | gpt-6-luna, only initial generation candidate | UNKNOWN: actual local model + immutable revision required |
| Backend-use entitlement / auth | UNKNOWN; vendor must authorize backend use and exact supported authentication | UNKNOWN; independent server authentication and inference route must be established |
| Dimensions / mode | N/A | UNKNOWN; exact dimension + NATIVE/EXPLICIT + supported dimensions parameter |
| Semantic contract | Strict schemas, store=false, stream=false, no tools | Registry ID/hash, tokenizer, document/query preprocessing, task pairing, normalization, FP32 representation, COSINE |
| Inference destination / data use | Vendor terms, retention/training/subprocessors/data-use approval required | Prove self-hosted inference, disclose any external upstream; routing through a gateway alone is not self-hosting |
| Environment / actors | Exact isolated environment and actor allowlist: OWNER TO FILL | Independent exact environment and actor allowlist: OWNER TO FILL |
| Provider/credential binding | Exact immutable revision ID/version/fingerprint + encrypted credential ID: TO FILL | Independent exact revision/credential refs: TO FILL |
| Signed security/budget authority | Signer/trust refs, pinned/admission/current policy IDs/hashes/epochs + validity: TO FILL | Independent exact refs + private grant: TO FILL |
| Validity | Exact UTC valid-from/until covering execution deadline: TO FILL | Exact UTC window: TO FILL |
| Cumulative live cap | Proposed PLAN once + GENERATE once, 2 calls total | Proposed SINGLE once + BATCH once, 2 calls total |
| Technical bounds | Concurrency 1, job deadline <=30s, <=512 output tokens/call, explicit input/response byte and unit limits; tighter guards win | Concurrency 1, <=30s, 1/2 fixed strings; explicit bytes/text/token/unit/resource limits; tighter guards win |
| Money | Currency + integer minor-unit ceiling + enforceable provider-side hard cap/non-overdraft isolated credit: OWNER TO FILL | Separate local execution ceiling/resources; external upstream would require new explicit spend approval |
| Usage uncertainty | Unknown charged invocation consumes authorization; stop, reconcile, no automatic refund/retry | Same; local errors do not imply zero execution |
| Payload scope | Fixed synthetic-only PROBE_INPUT + exact PlanDraft/ProviderQuestion schema hashes | Fixed synthetic-only PROBE_TEXTS + registry-dependent schema identity |
| Permission boundary | Four compatibility probes only; no promotion, activation, reindex, query generation or full learning-plan traffic | Same; no R2 writes, corpus ingestion or VPS deployment implied |

No per-request experimental header, client impersonation, cookie replay, Codex-only
entitlement, tool execution, implicit fallback, downgrade or auto retry. /models is
not an extra authorized call and is not proof of auth/schema/semantic support.

## Private transport approval

Operator must record Serve-only private routing, absence of Funnel/public exposure,
tailnet ACL, exact canonical hostname, TLS certificate/SNI, and every approved peer
address. Previous Funnel/address observations in the self-hosted document are historical,
not current verification. No change to Serve/Funnel/ACL/DNS was made in 9B.7.

The signed allowlist and private endpoint grant must bind exact destination/purpose/peer
set in every applicable pinned/admission/current security policy. Denied networks win.
Unexpected, mixed, extra or missing DNS answers reject. Numeric pinning, actual peer
verification, certifi/TLS hostname verification, no redirects/proxies/session-key logs
and destination-bound AES-GCM credential AAD stay mandatory. No global private-IP allow.
A laptop-to-VPS move is a new immutable provider revision; vector reuse needs verified
semantic-space equivalence and all surviving lineage proofs, otherwise explicit reindex.

## Approved preparation sequence (execution still blocked)

1. Operator authorizes isolated environment setup and safe synthetic-only data use.
2. Verify actual Embedding service/model/auth config read-only; no speculative probe.
3. Review separate key/trust mounts; write-only encrypted credential provisioning requires
   separate authorization. KEK/signing secrets never enter DB JSON/receipts/logs/Git.
4. Register signed security policy and CAS head, create exact provider DRAFT, then sign
   cumulative scoped budget permit against its real fingerprint, actors, environment,
   LIVE_COMPATIBILITY purpose, policy refs and UTC validity. These are mutations and were
   not performed here. Provider testing has no ACTIVE-operation circular dependency.
5. Export exact current probe payload/schema hashes offline; bind them to real registry
   refs where required. Record units/calls already consumed; policy replacement never
   resets cumulative authorization.
6. Owner signs the complete final execution sheet, including all exact refs, data use,
   actual auth support, caps and monetary enforcement. No blank fields accepted.
7. Submit only approved probe jobs; run bounded reviewed worker, stop after each result/
   unknown/failure. No hidden retries or another capability test after budget exhaustion.
8. Review persisted exact eligible job/call/schema/policy/usage evidence and sanitize report.
   Compatibility is distinct from semantic quality. Promotion/operation activation, corpus
   build, provider move and full-system user testing require their own approval.

## Offline commands and this audit evidence

From repository root (commands below do not execute a provider):

    backend/.venv/Scripts/python.exe scripts/prepare_provider_acceptance.py --output tmp/<fresh-acceptance-id>

After the independent nonsecret Embedding specification and registry decision are known:

    backend/.venv/Scripts/python.exe scripts/prepare_provider_acceptance.py --output tmp/<fresh-id> --embedding-spec <reviewed-spec.json> --embedding-registry-id <exact-id>

9B.7 exporter returned PREPARED_NOT_AUTHORIZED, external_calls=0.
requirements.json SHA-256:
23048fe761b06142a4218578824c0667153a7e40233214fd1b10713d518526e8.
The default exporter still says Embedding UNDECIDED without an exact spec, even though
the owner selected a hostname; do not reinterpret this as provider/model evidence.

Execution command template, **DO NOT RUN without the complete separate approval**:

    cd backend
    .venv/Scripts/python.exe ../scripts/provider_worker.py --batch-size 1 --concurrency 1 --allow-live-provider-cost

Do not add --loop, --index-builds or a second invocation unless specifically approved.
The scheduler may choose any admitted queued job: require an empty/dedicated queue and
allowlisted actors/permits for exactly the approved probes before running it.
A worker budget flag does not itself authorize spend. Maintenance-only also mutates
jobs and is outside this read-only audit.

## Sanitized result sheet

Record environment/source SHA; exact provider/check/job/call/credential reference IDs;
schema/payload hashes; policy/permit refs/epochs; submitted/finished UTC; safe result code;
bounded provider request ID only when supplied; usage-known flag and numeric usage;
charged calls/units and actual cost if demonstrable; cap remaining; revocations; reviewer.
Never include raw headers, secret values, private prompts, bearer tokens, DSNs or answer
banks. Mark failures honestly. Valid JSON/HTTP 200 is not semantic quality or proof of
an advertised physical model. Current live outcomes: PLAN, GENERATE, SINGLE, BATCH all
NOT_RUN; operational promotion/activation NOT_RUN.

# Phase 9B.0A-A1 - isolated secure provider transport

A1 implementation for review. Design PR #14 was accepted at
`728c7f34d3f9ae3bc3854e53550e3b0e9d61fb12` and merged using merge commit
`1eeb246e86c49b28e69f68e4d603c0335d027c34`. Main Checks run
[48782539547](https://github.com/hung981vpp/iterprep/actions/runs/48782539547)
succeeded before creating `feat/ai-provider-transport` (8 successful jobs; the
main-only image-publish arrangement intentionally skips backend-image in Checks).

This module is NOT wired into application startup, HTTP APIs, LangGraph, the worker
or RAG. It does not create provider records or authorize paid calls. The existing
OpenAIProvider/FakeProvider, workflow validation, quotas, source/evidence guards and
Phase 4-9A algorithms remain unchanged. A2-A6 are not implemented.

## Contracts and seams

Code lives in [provider_transport](../backend/app/agents/provider_transport/__init__.py):

| Module | Responsibility |
|---|---|
| contracts.py | Frozen, strict ProviderRef/SecurityPolicyRef/BudgetPolicyRef with UUID, version, SHA-256 and environment; explicit ProviderSpec, SecurityPolicy, Limits and CallBudget; destination/purpose-bound in-memory credentials; independent GenerationAdapter and EmbeddingAdapter ports. |
| urls.py | Narrow canonical HTTPS URL grammar, exact origin/path prefix, public-address checks. |
| tls.py | Explicit certifi client context without SSLKEYLOGFILE inheritance; key-logging/TLS validation at construction, preflight, handshake and I/O. |
| diagnostics.py | Permanent source-logger filters scoped by ContextVar to A1; fixed safe operational events and separate internal correlation IDs. |
| representation.py | Target float32 conversion/validation for the new embedding adapter only. |
| network.py | Bounded OS DNS wait; numeric TCP connect; actual socket peer verification before TLS/writes; TLS SNI and certificate hostname verification; absolute deadline and wire/header bounds. |
| transport.py | One HTTP/1.1 attempt using HTTPCore; no proxy/redirect/cookie layer; bounded strict JSON and safe error taxonomy. |
| adapters.py | Responses, Chat Completions, embeddings and the Xingchi Responses profile; same PlanDraft/ProviderQuestion contracts and existing annotation conversion. |

The caller supplies every security limit, exact policy reference, model, auth profile
and endpoint. There are no operational URL/model/key/budget defaults. A reference's
shape/equality is validated here; registry signature, content-hash verification,
status/expiry/revocation and current restrictive-head resolution belong to A2/A3.
CallBudget is a typed per-call envelope, NOT a quota ledger or live-execution permit.
It cannot replace the existing reservation/lease/transaction admission guards.

GenerationAdapter.generate(payload, kind, budget) returns the existing Generated
shape. EmbeddingAdapter.embed(texts, budget) returns immutable float32-representable vector tuples, usage and an optional provider request ID.
Adapters pin their ProviderSpec, rather than accepting per-request URL/model/header
arguments. A future A3 facade can use separate instances; no facade/routing change is
made now. SecurityPolicy includes an explicit denied_networks tuple for operator-owned
public/VPS CIDRs in addition to non-weakenable special-address exclusions.

Credentials are synthetic or trusted in-memory injection in A1. SecretStr values are
excluded from repr; bindings include exact provider ref, credential ID, purpose and
canonical destination. Only Bearer and the reviewed vendor header can be emitted.
There is no arbitrary-header port. A2 must provide encryption/key custody and A3 must
resolve credentials per authorized job, without global secret-bearing client caches.

## Wire contracts

- OPENAI_RESPONSES_V1 posts only /responses: instructions/input, strict text.format
  JSON schema, explicit max_output_tokens, store=false, stream=false and no tools.
  Require completed status, one completed assistant message, one output_text and no
  refusal/tool output. Bounded reasoning records may precede the message; their text
  is not executed or used as structured business output.
- OPENAI_CHAT_COMPLETIONS_V1 posts only /chat/completions: trusted system/untrusted
  user messages, strict response_format.json_schema, one choice and explicit tested
  max_completion_tokens OR max_tokens profile. Require finish_reason=stop and reject
  refusal/function/tool output. Never switch token parameter or protocol on error.
- OPENAI_EMBEDDINGS_V1 posts only /embeddings with float encoding. EXPLICIT sends
  dimensions; NATIVE omits it only when explicitly configured. Both require a pinned
  embedding-space ref/dimension, valid count/indices and finite nonzero vectors of
  exactly that size. Admission accounts for dimensions times batch size and the V1
  64-character numeric wire profile against response/node ceilings before HTTP; an
  over-budget batch fails without a provider call. Model names and dimensions do not establish space equivalence.
- XINGCHI_RESPONSES_V1 is a Responses profile restricted to the exact
  https://api.xingchiapi.com/v1 origin/prefix. Bearer REQUIRED/OPTIONAL/PROHIBITED is
  explicit; the specifically named vendor header is required and destination-bound.
  The initial generation candidate is gpt-6-luna, used only in synthetic profile tests.
  No backend/auth/strict-schema/live compatibility is claimed. No client impersonation.
  This profile cannot be silently selected for Chat or embeddings.

Strict output parsing rejects duplicate JSON keys, code fences, nonfinite/overflow
numbers, excessive depth/items and Pydantic field/type violations. Question annotation
lists become the existing option-ID maps only after validation; duplicate IDs fail.
This is structural validation, not semantic quality, grounding or expert approval.
Existing validate_output and downstream release/assessment guards remain authoritative.

Missing/partial usage is usage_known=false, never zero spend. Invalid numeric usage
fails safely. Successful usage is numeric metadata only. Errors use fixed ProviderError
codes; upstream bodies, headers, Pydantic inputs and raw context are not echoed/logged.
retryable is information for the future workflow owner, not a transport retry. A1 has
no retry loop, protocol downgrade, implicit provider fallback or model discovery.

## DNS and TLS proof boundary

The supported seam is HTTPCore 1.0.9 NetworkBackend/NetworkStream. The accepted lock
already contains httpcore==1.0.9 and certifi==2026.11.20; they are now declared direct
runtime dependencies without changing the lock versions. HTTPX/SDK routing is not used.

1. Canonicalize once: HTTPS only, port 443 only, exact prefix, ASCII DNS labels.
   Reject userinfo, whitespace/control characters, queries/fragments, percent/encoded
   separators, backslashes, dot segments, IP literals/numeric aliases, trailing-dot
   hostnames and IDNA/punycode in this deliberately narrow V1 grammar.
2. The bounded OS getaddrinfo lookup follows DNS aliases and returns final A/AAAA
   addresses. Validate the ENTIRE result; mixed public/private answers are rejected.
   Global multicast/reserved, mapped/transition IPv6, internal/metadata/Tailscale and
   explicit denied CIDRs cannot pass. No historical DNS cache authorizes a connection.
3. Select one public numeric address deterministically. Use a socket of the matching
   address family and connect to that numeric address, never independently resolve
   the hostname again. No next-address fallback or reconnect retry.
4. Check getpeername against that exact address and port before TLS. Wrap the socket
   with the ORIGINAL hostname as server_hostname; require check_hostname, CERT_REQUIRED
   and minimum TLS 1.2. Verify the actual peer again after TLS and before every write.
   Credentials are sent only on this verified TLS stream.
5. Each call uses a fresh HTTP/1.1 pool with zero retries/keepalive, no proxy and no
   cookie/redirect machinery. Disable compression by accepting identity and rejecting
   encoded responses. Ambient proxy/SDK URL/CA environment variables do not route or
   change the default certifi trust store. Test CA injection is trusted composition
   only and never disables certificate/hostname verification.
6. An absolute monotonic deadline covers input preparation, concurrency wait, DNS,
   connect, TLS, writes, each read and parsing. Per-I/O limits intersect remaining time.
   Request/body/header/wire/JSON and batch limits remain enforced. Slow trickle does
   not reset the deadline; unsolicited informational responses are rejected.

A stalled OS DNS function cannot be forcibly cancelled in Python. Caller wait still
expires; one of four global daemon lookup slots remains occupied until the actual
lookup ends. Saturation fails closed, without spawning unbounded replacement threads
or keeping the process alive at exit. DNS workers never receive keys or request bodies.
HTTP concurrency is bounded per shared SecureTransport instance; A3 must retain shared
instance admission plus existing global/per-owner quotas, not create a limiter per job
and claim that it enforces a global budget.

## Offline acceptance and commands

All fixtures are SYNTHETIC_CONTRACT. No test contacts Xingchi/OpenAI/R2 or demonstrates
live compatibility/semantic AI quality. The certificates, canary secrets, plans and
questions are newly synthesized test data; private banks and actual users are absent.

From backend (using an empty working directory or disabling local .env discovery
for full regression):

```text
python -m pytest tests/provider_transport -q
python -m ruff check .
python -m ruff format --check .
```

Original reviewed HEAD 4dc9566 had Windows A1 result: 127 PASS, 0 FAIL, 0 SKIP,
including real loopback TLS peer/SNI/certificate-negative tests. The loopback tests
exercise the stream primitive directly; they do not relax public-address admission.
The full backend regression and authoritative Linux counts are recorded in the PR/CI.

CI additionally runs `python tests/provider_transport/run_native.py` on its disposable
Ubuntu runner. The reviewed helper starts a separate root-owned network namespace
using sudo/unshare, verifies it differs from the host namespace, brings up only its
loopback and assigns a synthetic public-format fixture IP there. No external interface
or default route exists. It cannot modify host/VPS network configuration. The child
gets an allowlisted environment without runtime credentials/DSNs. Production URL,
public-IP, peer and TLS checks execute unchanged; a static fixture resolver directs
provider.example to this isolated socket, and a newly generated test CA is trusted.

The original 11 native cases verify end-to-end HTTPCore numeric binding, real TLS/SNI/peer,
no second DNS lookup, rebinding/mixed-answer rejection, hostname/untrusted/expired
certificates, zero credential writes on TLS failure, no redirect following, ambient
proxy isolation, slow-trickle deadline, header/body bounds, concurrent admission and
slot release, malformed/informational framing. They are not collected as passing
fake tests on Windows; CI must execute them, not skip or weaken them. If the namespace
or secure transport cannot be demonstrated, A1 stays blocked for review.

Golden wire tests pin literal wire fields and SHA-256 of the accepted model schemas:
PlanDraft 3c273edcbc3bccaf3f751cdca09e8392be74e5322a6942f3cf9c0271f4f7d53f;
ProviderQuestion d2a4274b2fc04f2d974df1e5910c15016cc511e8d17f3f68fe7c1634502f5382.
A schema change therefore needs an explicit wire-contract review. No code constructs
expected wire JSON by invoking the adapter under test.

## A1 security/contract review follow-up (F01-F04)

Review baseline is `4dc9566b3cf4b79b860c28ade1180644630c58b4` in Draft PR #15.
All original wire golden assertions, strict schemas and eleven namespace cases remain.
This follow-up does not change legacy OpenAIProvider, rag.pipeline.vector, source data,
Rasch/EAP/Bayes/GACAT, runtime routing, DB schema or A2-A6 scope.

### F01 - no implicit TLS session-key logging

Python create_default_context reads SSLKEYLOGFILE, even when a certifi cafile is passed.
A1 now constructs PROTOCOL_TLS_CLIENT explicitly, loads only certifi roots by default,
keeps CERT_REQUIRED/check_hostname/minimum TLS 1.2, and enables strict/partial-chain
verification flags. It does not read or rewrite SSLKEYLOGFILE or other process env.
No temporary environment removal or per-request global setting is used.

Trusted injected contexts must also have keylog_filename=None. Reject rather than
silently clearing the caller's setting. Revalidate at each POST, before handshake and
before encrypted read/write, so a later accidental change fails before credentials
are transmitted. Contexts are trusted composition objects owned exclusively while in
use; they are not mutable request input. Existing caller-created key-log files are
neither deleted nor modified by rejection. A caller's earlier external logging cannot
be undone. Tests use newly generated certificates and temporary paths; the production
certifi context and injected synthetic-CA contexts still verify hostname and peer.

### F02 - upstream DEBUG/trace isolation

Audited installed HTTPCore 1.0.9 _trace.py and synchronous connection/http11 source:
receive_response_headers.complete includes raw headers and the reason phrase;
failed events include exception repr. Safe exception handling alone did not stop that
logging before A1 received the response.

The five pinned logger names (httpcore.connection/http11/http2/proxy/socks) have permanent
source filters. A ContextVar suppresses their entire records only while an A1 POST is
active, including pool cleanup. Source filters act before handlers/root/QueueHandler;
raw args/exception metadata are not sent to application handlers. Levels and filters
are not temporarily changed per request. Other threads and legacy users outside this
context retain their logging behavior. Dependency upgrades must repeat this audit;
a regression test checks the installed pinned source's logger set.

A1 emits its own fixed started/completed/failed DEBUG events. Extra fields are the
internal UUID correlation ID, allowlisted adapter and allowlisted error code (unknown
codes become provider_error). Do not log upstream IDs, headers, reason phrases, bodies,
URLs/models, exceptions or raw context. No user trace callback is accepted. Tests capture
both formatted output and LogRecord fields under DEBUG, including reflected credentials,
malformed protocol lines, upstream error bodies, failure reset and concurrent requests.

### F03 - target embedding representation and A4 hashing

Only the new embedding adapter converts each validated value once to IEEE-754 binary32
using struct pack/unpack. Reject conversion overflow, converted nonfinite values and a
vector that becomes all zero after rounding. Mixed vectors may contain rounded zeros
if another coordinate remains nonzero. Smallest nonzero subnormal and largest finite
binary32 values remain valid. No clipping, rescaling or normalization is performed.
For example, input 0.1 becomes the exact binary32-representable Python value
0.10000000149011612. Original input data and source provenance are not rewritten.
Legacy vector() retains its existing float64 behavior and validations.

A4, not A1, owns vector checksums and derived-index persistence. Its versioned canonical
VECTOR_FP32_LE_V1 hash must use the validated/stored float32 representation (dimension
header plus canonical little-endian float32 bytes), never original JSON spelling or
float64 input bytes. It must verify the exact representation on storage/readback,
including signed-zero handling, and preserve original producer/source/index lineage.
This proposal does not implement an index hash, infer equivalent embedding spaces,
backfill old hashes or mutate frozen source_chunks.

### F04 - optional provider request ID

TransportResponse is a Mapping of business JSON with a separate optional
provider_request_id. It has no raw headers field; its repr excludes body/ID. Accept a
single x-request-id OR request-id header (case-insensitive), at most 128 ASCII bytes,
matching [A-Za-z0-9][A-Za-z0-9_.:-]{0,127}. Missing, malformed, duplicate or conflicting
headers yield None, even if duplicates happen to agree. Exact/substring credential
reflections are also discarded. Do not trim/reconstruct arbitrary values, take the
body's response object ID or create an ID when none was supplied.

Generated.request_id and Embedded.request_id retain this optional provider-reported ID.
Known HTTP/body-read/parse or post-response validation errors retain it through the
A1-only ProviderResponseError subclass; the legacy base ProviderError is unchanged.
The error's string/args remain its sanitized code, never metadata. Before validated
response headers (DNS/TLS/early protocol failures) the provider ID remains None.
The independently generated internal_correlation_id is used only for safe operational
logs and never fills these fields or becomes upstream evidence. Provider IDs are not
logged and do not attest authentication, uniqueness, model identity or capability.
Invalid optional IDs do not invalidate otherwise valid business output; malformed HTTP
still fails the normal protocol guard. No raw response headers cross the transport port.

### Follow-up acceptance evidence

Windows A1 follow-up: 186 PASS, 0 FAIL, 0 SKIP. The additional 59 cases cover all four
findings, preserve the prior 127 assertions, and use synthetic credentials/certificates.
The namespace runner now executes 19 cases (original 11 plus 8), including actual TLS
with SSLKEYLOGFILE set, late key-log mutation, reflected/malformed DEBUG data, float32
boundary rejection/conversion and provider-ID propagation. Linux execution and full
backend/native PostgreSQL/RLS counts are recorded against the exact final HEAD in
PR #15/its CI; no fake or skipped native run is counted as proof. Existing evidence
artifacts are retained; follow-up manifests use a new local output directory.

References for the audited behavior:
[Python SSL contexts and key logging](https://docs.python.org/3.13/library/ssl.html#ssl.create_default_context),
[HTTPCore logging](https://www.encode.io/httpcore/logging/).

## Remaining boundaries

A2 credentials/config/Admin APIs, A3 resolver/job pins/workers, A4 indexes/RAG, A5 Admin
Web and A6 authorized live acceptance remain unimplemented here. No executable SQL,
Cloud migration, runtime routing/environment change, VPS/CD mutation, live/billable
request, assessment algorithm change or real approval/calibration is included.
No operational provider can be VERIFIED based on these offline fixtures. Main's existing
image-publish workflow may run following the authorized design merge; this task does
not enable deployment. Stop at the separate A1 Draft PR; do not merge it or start A2.

References used for the implementation seam/wire review:
[HTTPCore network backends](https://www.encode.io/httpcore/network-backends/),
[pool controls](https://www.encode.io/httpcore/connection-pools/),
[structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs).
The installed pinned library source and offline tests, rather than an upstream promise,
are the compatibility evidence for this implementation.


## A3 integration note

The original milestone above is preserved as review history. A3 now consumes the A1
ports in a separate private leased provider-test worker and injects the exact resolver
into API/legacy worker composition. See [A3 runtime contract](ai-provider-runtime.md).
Queued intent is not live acceptance; ai-v2 index admission/promotion remain unavailable
until their A4/A6 gates. No historical keys, capability evidence or jobs are backfilled.


## M3 — Purpose-scoped private gateway grants

The owner selected the existing Tailscale 9router gateway for both Generation and
Embedding. PrivateEndpoint now permits either GENERATION or EMBEDDING, with a
separate exact-purpose grant for each. This extends the earlier embedding-only
contract without installing a grant, changing public-only defaults, or modifying
runtime routing. The signed registry and every pinned/admission/current policy
must agree on canonical destination, purpose and exact peer addresses.

An Embedding grant still cannot authorize Generation. Missing, wrong-purpose,
withdrawn, mismatched and denied peers reject before credential decryption and
again at INSPECT/finalization. DNS pins, peer/TLS hostname verification and source/
policy history remain unchanged. Offline regressions cover both purposes and the
Linux isolated TLS fixture exercises both HTTP paths. See the M3 acceptance
report for actual runs and outstanding live prerequisites.

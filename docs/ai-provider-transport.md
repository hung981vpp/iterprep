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
shape. EmbeddingAdapter.embed(texts, budget) returns immutable vector tuples and usage.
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

Windows A1 result at implementation handoff preparation: 127 PASS, 0 FAIL, 0 SKIP,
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

The 11 native cases verify end-to-end HTTPCore numeric binding, real TLS/SNI/peer,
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

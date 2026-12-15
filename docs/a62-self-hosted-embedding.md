# A6.2 - Self-hosted Embedding acceptance

Status: **live NOT_RUN / owner approval pending**. No provider request, credential
creation, policy registration, public exposure or hosted mutation is authorized by
endpoint selection. This is an additive update to [the live runbook](provider-live-acceptance.md).
Accepted A6.1 merge: da1c9e7c85c4b155be058354be517842c884a172.

## Local read-only findings

On inspection the supplied hostname `laptop-hwungg.taild9f745.ts.net` already had
**Funnel enabled**, forwarding HTTPS to 127.0.0.1:20128. The listener is a Node 9router
process, not evidence of a local embedding inference model. Docker daemon was unavailable;
no Python/Ollama/llama inference process or relevant Embedding provider configuration
was established by the inspected local metadata. Model catalog entries are not a
configured model. Actual model, dimensions, dimension mode, authentication, preprocessing
and inference location remain UNKNOWN. No endpoint or /models request was sent.

Tailscale locally reports 100.88.17.26 and fd7a:115c:a1e0::2830:111b. These are observed
candidate addresses only, not signed peer approval, DNS verification or connectivity
acceptance. Existing Funnel was neither enabled nor disabled by this task. Operator
must confirm a Serve-only private destination, tailnet ACLs, correct local inference
route and absence of public exposure before any execution approval. If 9router routes
to an external model, that is not self-hosted inference and requires a revised data-use/
spending scope. Do not assume the service behind this hostname is the selected model.

## Minimal signed private transport extension

SECURITY documents optionally add `private_endpoints`:

```json
{
  "base_url": "https://synthetic-node.synthetic-tailnet.ts.net/v1",
  "purpose": "EMBEDDING",
  "peer_addresses": ["100.64.0.7"]
}
```

The example is synthetic, not an operational grant. Each exact canonical URL must also
be allowlisted. Only literal individual CGNAT Tailscale IPv4 or Tailscale ULA IPv6
addresses are accepted in an exact four-label .ts.net hostname grant; no CIDRs,
localhost/metadata/RFC1918 wildcard or general private-network override. Generation
cannot use this exception. Every pinned/admission/current signed security policy must
approve the same endpoint/purpose and peer set. Missing or changed permission fails
closed. Denied networks still take precedence.

DNS answers must equal the approved set exactly, within configured limits. Numeric TCP
pinning, actual peer checks, hostname/SNI certificate validation, certifi, TLS minimum,
no key logging, no redirects/proxies/retries and destination-bound credentials remain
unchanged. A public answer for a private grant or any extra/missing peer is rejected
before TCP. No re-resolution or alternate IP/model fallback occurs after failure.
The registry is operator-managed at runtime; no backend/frontend rebuild is needed to
change a signed grant, provider revision or Admin-managed configuration. An already
running job cannot silently receive broadened authority. No schema migration is needed:
the new optional field lives in the existing immutable signed policy body.

## Exact approval sheet still required

| Purpose | Candidate | Unresolved authorization |
|---|---|---|
| Generation | Xingchi https://api.xingchiapi.com/v1, gpt-6-luna, Responses, XINGCHI_RESPONSES_V1 | Backend/auth profile permission, credential ref, data-use agreement, validity and monetary hard cap |
| Embedding | https://laptop-hwungg.taild9f745.ts.net/v1, OPENAI_EMBEDDINGS_V1, independent STANDARD_V1 Bearer credential | Serve-only isolation, actual local model/revision, dimensions and EXPLICIT/NATIVE mode, auth support, exact peer/DNS set and semantic contract |

Approve each purpose independently. Proposed first wave: PLAN and GENERATE (one call
each, 512 output tokens maximum); SINGLE and BATCH (one call each, respectively one/two
fixed synthetic strings). Concurrency 1, 30-second job deadline, no automatic retry,
downgrade or alternate model. Local Embedding has a separate permit, two-call cumulative
execution cap and resource/request limits; it must not consume Generation spending
permission. Failure/unknown invocation stops the wave. Technical units do not cap money.
Generation requires currency/minor-unit ceiling enforced by a provider hard cap or a
separate non-auto-topup, non-overdraft balance; never assume shared account balance is
a test budget. Local Embedding must disclose any external upstream before approval.

The owner must approve environment/actors, synthetic-only payload hashes, exact validity,
per-purpose caps, encrypted credential provisioning and signing/trust references. After
provisioning in an authorized isolated environment, record exact provider/version/hash,
credential IDs, signed policy/permit refs and schema hashes in a final execution sheet
and obtain explicit execution approval. Do not place secret values in that sheet.
Current probe input/schema hashes are exported offline by prepare_provider_acceptance.py.
The existing reviewed worker command is used only after that approval; no daemon starts.
No provider promotion, operation/production activation, index build or reindex permission
is implied by approval of four compatibility probes.

## Laptop to VPS portability

A VPS move creates a new immutable provider revision and signed destination/peer policy,
with its own credential, permit, budget and lifecycle. Pin model revision, dimensions,
query/document preprocessing, tokenizer, task pairing, normalization, FLOAT32/COSINE
representation and provenance. Reuse vectors only through the existing reviewed
embedding-space equivalence and lineage gates. Host/model name or dimension equality
is not equivalence. Otherwise explicitly build/quality-review a new index and rebind a
new operation draft. No silent provider switch or model fallback. This task deploys
nothing on VPS, changes no ACL/Funnel setting and creates no real equivalence proof.

## Evidence and next work

Offline regressions cover exact policy/guard agreement, private DNS rejection, denied
networks, peer mismatch and original public-only behavior. Linux no-egress namespace
CI adds real synthetic TLS on an individually permitted CGNAT address with correct SNI;
this proves transport mechanics, not the real tailnet endpoint or model. Live probes,
real compatibility/usage and semantic quality remain NOT_RUN. Existing research,
assessment, learning, optimized CI and .vscode remain unchanged.

Since external prerequisites block live acceptance, Phase 9B.1 Learner Assessment UI
can proceed independently using isolated repository/HTTP fixtures. It must not treat
those fixtures as real learner evidence, bypass backend readiness, or include a
production fake-data switch.


## Focused review: execution-time private grants

Runtime binding now fails before AEAD credential decryption if the exact tailnet grant
is absent, has changed destination/peer set, or any applicable signed security guard
denies any approved peer. Probe AUTHORIZE and INSPECT share this validation. Managed
call/index guard validation repeats it during preflight/INSPECT/finalization, even when
no new connection will occur. A narrowed current policy cannot accept an in-flight
result simply because the network call already completed. Known usage and immutable
pins are retained on rejected synthetic outcomes; no automatic retry is added.

Isolated regression cases replace signed current policies before authorization and
inside a fake Embedding call, covering missing/withdrawn/wrong-destination/peer mismatch
and IPv4/IPv6 denied ranges. Assertions verify zero preflight calls/decryptions, one
in-flight invocation, rejection before a second decryption, preserved usage/pins and
no successful compatibility evidence. Historical config/lineage readers are unchanged;
this execution-time fence does not convert auth withdrawal into historical deletion.

The final AI business-result pinned-context check also repeats the private grant fence
against provider-pinned, job-admission and current SECURITY policies after individual
calls have settled. No credential is needed for this check. The historical read path
explicitly skips this execution-only test; existing integrity/source/evidence and
operation-replacement checks still apply.

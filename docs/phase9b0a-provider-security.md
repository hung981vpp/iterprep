# Provider management - security analysis and lifecycle

DESIGN ONLY. PROPOSED controls, not implemented protections or a penetration-test certificate.
The audit inspected repository source/migrations and public documentation only. It did
not read .env contents, decrypt credentials, access Cloud databases or send authenticated
provider requests. The operator-supplied header value is intentionally not reproduced.

## Trust boundaries and prioritized findings

| ID / priority | Evidence and impact | Proposed control / scope of finding |
|---|---|---|
| SEC-01 / high design blocker | provider.py:43-45 constructs an SDK client without application URL/redirect/response-size policy. A future admin-controlled URL could turn key-bearing requests into SSRF or key exfiltration. | Require the transport gate below before dynamic endpoints are accepted. There is no current learner URL parameter; this is not a demonstrated unauthenticated exploit. |
| SEC-02 / high design blocker | settings.py:33 stores a SecretStr process key; main.py:60-63 and ai_worker.py:76-84 construct shared clients. No encrypted DB credential store or destination/version binding exists. | Add envelope encryption, immutable destination-bound credential IDs, narrow resolution and a fixed masked DTO. Current environment storage is not evidence of plaintext DB leakage. |
| SEC-03 / high correctness blocker | service.py:34-55 and rag/service.py:64-88 identify embedding compatibility by registry/model/dimensions and hardcoded vendor. source_chunks is frozen after activation. | Keep legacy checks and require an explicit semantic-space contract and derived index for ai-v2. Never infer equivalent bases or overwrite frozen vectors. |
| SEC-04 / high integrity blocker | service.py:65-80, maintenance SQL:23-26 and learning/service.py:139-148 require current exact operation policy. | Extend these checks with provider/check/index IDs. Preserve replacement invalidation, terminal history and learning recovery; do not silently repoint jobs or plans. |
| SEC-05 / high design blocker | settings_routes.dart:6-12 delegates to a placeholder. No admin provider API currently exists. | Implement current DB admin/account checks and RLS before any configuration mutation/test. A frontend Admin label or CORS is not authorization. |
| SEC-06 / medium compatibility risk | provider.py:78-152 assumes Responses parsing, dimensions and particular error/usage fields. | Test exact protocol/schema/parameters/error normalization; unsupported or unknown capability blocks activation. Do not catch-and-retry through another provider. |

Locations refer to the [audited baseline](phase9b0a-provider-management.md#review-package).
No severity is assigned to speculative production network setup or unverified claims
about the gateway. Infrastructure egress/key custody is not visible from this audit.

## Secrets and key custody

- Encrypt credential payloads in the backend using a vetted AEAD implementation
  (proposed AES-256-GCM). Generate a random DEK per immutable credential version;
  use independent CSPRNG nonces. Authenticate provider key/purpose, destination,
  credential ID, environment and format version as AAD. Reject any AAD/tag mismatch.
- Wrap the DEK using a separately held KEK and key-version identifier. KEK material
  lives in an operator-controlled restricted secret mount or approved key manager,
  outside PostgreSQL, Git, images and UI. Do not derive it from an API key, JWT or
  service_role. Local tests use synthetic keys; no production bootstrap is performed.
- Add the cryptographic dependency explicitly to the runtime lock if implementation
  uses it; do not rely on an incidental transitive package. Do not implement encryption
  primitives yourself or use deterministic/convergent encryption for deduplication.
- Save only ciphertext/envelope in the private store. Resolve the exact envelope for
  a live authorized job; decrypt outside the SQL transaction, use briefly in memory,
  avoid long-lived mutable client caches and discard references. Python cannot promise
  complete zeroization; protect worker process access, crash dumps and diagnostics.
- Runtime cannot list or decrypt arbitrary credential versions. Admin can replace a
  value but never retrieve a saved plaintext/ciphertext through HTTP. Return a fixed
  mask ******** and configured flag; do not expose a key suffix, length or raw hash.
- Treat Xingchi x-openai-actor-authorization as a secret-bearing value even if the
  supplied example might be public. Persist it encrypted and permit only its reviewed
  header name/profile on the pinned Xingchi origin/prefix. No general custom-header
  dictionary, Host override, proxy credentials or impersonated coding-client identity.
- Credential reuse is allowed only for the same purpose/destination and approved
  provider relationship. Changing base URL cannot redirect a previously saved key to
  another destination. Key rotation creates a new credential/provider revision and
  requires fresh capability evidence. It does not silently change running jobs.
- KEK rotation rewraps DEKs through a narrow audited operation. Configuration identity
  depends on credential ID, not randomized ciphertext/wrapped-key bytes. Rewrapping
  must not change the underlying secret or its authenticated binding. Keep old KEKs
  only as required for verified recovery; test backup/restore separately from DB dumps.
- Local revocation blocks future authorizations/results; it cannot revoke an upstream
  token or retract an HTTP request. Upstream rotation/revocation is an operator action.
  Unreferenced staged secrets expire under explicit retention policy. Do not purge
  referenced history or destroy needed keys as an automatic rollback shortcut.

Secret writes use a bounded HTTPS body, never URLs/query strings or command arguments.
Sensitive admin input is write-only, cleared after save/logout and never persisted in
browser storage. No saved-secret reveal control. Do not echo raw Pydantic validation
input, request bodies, Authorization headers, SDK exception bodies, APM traces or keys
inside idempotency/audit payloads. SecretStr is only one layer. Secret-bearing receipt
hashes use a separately keyed HMAC with retained key-version metadata for replay; safe
metadata fingerprints are ordinary canonical SHA-256. A compromise of runtime + KEK is
outside the protection of DB encryption alone; document operator access and recovery.

## Mandatory outbound gate

The same gate applies to generation, embeddings, model discovery, capability probes
and reindexing. Admin authorization alone is not permission for arbitrary HTTP.

1. Parse/canonicalize a versioned base URL. Require HTTPS, exact approved hostname,
   explicit canonical path prefix and port 443 for the first implementation. Reject
   userinfo, query, fragment, controls, backslashes, encoded separators, ambiguous
   dot segments, IP literals/alternative numeric IP forms and unsupported IDNA forms.
   Canonicalize a harmless trailing slash once, then freeze the value/fingerprint.
2. Restrict destinations to an operator-owned versioned allowlist. The initial gateway
   is a proposed allowlist entry, not production authorization. App admin cannot
   expand this allowlist, alter trust stores or disable certificate checks through UI.
3. Resolve all A/AAAA/CNAME results using bounded resolution. Reject a result set with
   any non-public/special address: loopback, private, link-local, ULA, multicast,
   unspecified, mapped private IPv4, metadata, Tailscale/internal/VPS/container ranges.
   Revalidate on every connection/retry; a historical test/DNS result is not authority.
4. Bind the actual connection to an approved public resolution while preserving the
   original TLS SNI/hostname and certificate-chain verification. A resolve/check followed
   by ordinary independent hostname resolution is insufficient against DNS rebinding.
   Proposed implementation seam is a reviewed pinned resolver/network backend beneath
   the HTTP client. Verify feasibility against pinned HTTP libraries before enabling
   any dynamic endpoint. Equivalent egress enforcement may be reviewed separately;
   do not silently ship a weaker transport if the client cannot support this seam.
5. Disable redirects, auto-discovery URLs, cookies, ambient HTTP proxy variables and
   environment-based SDK routing. Build only fixed relative API paths inside the
   approved prefix; do not let urljoin discard /v1 or accept a complete returned URL.
   model_catalog_url must match the derived approved /models path, never arbitrary input.
6. Build an auth/header allowlist per adapter/auth profile. Send credentials only after
   target validation. Do not forward keys, the vendor header or cookies to redirects,
   embedding/generation peers, fallback endpoints or provider-returned links.
7. Use bounded connect/read/write/pool and total wall deadlines, cancellation and
   concurrency limits. Effective timeout cannot exceed existing job policy/lease.
   Transport retries are zero; existing graph retries own the shared remaining budget.
8. Bound request bytes, headers, response bytes, decompression, JSON depth and object/
   vector counts. Proposed review ceilings: 64 KiB admin config body, 32 KiB upstream
   headers, 2 MiB request and 8 MiB response, with lower per-operation policy limits.
   Embed batches must account for dimensions and worst-case response size, not just
   item count. Do not parse an unbounded error or buffer a whole oversized response.
9. Reject unexpected streaming, tool calls, malformed content type/JSON, non-finite
   values, overflow and ambiguous completion status. Normalize safe errors; do not
   infer schema/endpoint support from HTTP 200 or a model list. No provider text can
   execute code, cause a fetch or change the graph/tool allowlist.

These are proposed security ceilings, not validated production budgets or scientific
thresholds. If application-level DNS binding or equivalent enforcement is unproven,
provider tests/activation must remain disabled. TLS verification is never relaxed to
make gateway tests pass. A synthetic local test CA is permitted only in isolated tests.

## Activation and concurrency

Reuse the existing policy fence (247,9). Provider state/credential revocation, index
revocation and operation replacement must acquire its exclusive form BEFORE row locks,
using statement-level fences/guarded commands. Existing work takes its shared form.
Preserve the ordering prefix policy -> source (247,8) -> evidence (247,5) -> prerequisites
(247,1). New quota operations acquire the existing quota fence before their queue row;
new code must never hold quota/source/job locks and then acquire policy in reverse.
Document and test the exact order against all existing maintenance/finalizer paths.
No broad UPDATE grant is required to participate in this fence.

```mermaid
sequenceDiagram
  participant A as Admin
  participant D as PostgreSQL
  participant W as Worker
  participant P as Provider
  A->>D: Create immutable revision + encrypted credential
  A->>D: Queue bounded synthetic capability test
  W->>D: Claim lease; authorize exact pins + budget
  D-->>W: Commit preflight; encrypted credential handle
  W->>P: Bounded HTTPS request (no SQL lock held)
  A->>D: Retirement/revocation under exclusive policy fence
  P-->>W: Response
  W->>D: Finalize with shared fences; recheck lease/pins/revocation
  D-->>W: Reject stale result or accept matching terminal evidence
  A->>D: Explicit activation with If-Match, readiness, impact + audit
```

A revocation committed before preflight causes zero provider calls. Once preflight
has authorized an operation, an external request may already be in flight; no DB lock
is retained to pretend otherwise. If revocation wins before finalization, do not accept
the result. If finalization commits first, historical outcome remains immutable;
current usability is evaluated separately. Test both interleavings explicitly.

Operation replacement keeps current job/plan invalidation semantics. A copy of an old
config may be rolled forward as a new revision only if current credentials, capability
attestations, space/index, evidence/source and budgets still qualify. No revoked-key
resurrection or historical row edit. Missing/stale checks block activation; do not
hot-swap provider or fall back to an environment/default endpoint.

Capability attestations should be valid through a proposed job's deadline at creation;
otherwise readiness fails before reserving/executing. A job pins its accepted test IDs;
a later routine test does not overwrite them. Explicit revocation still blocks use.
Caches cannot bypass current status or authorize indefinite use of an expired test.

## Audit and failure behavior

Audit immutable actor, operation, reason, before/after revision IDs, masked credential
reference, check/index IDs, config hash, timestamp and sanitized outcome. Log external
request IDs/latency and bounded numeric usage, not bodies or raw provider context.
Authorization failures and denied destinations are audited without secrets. Terminal
persistence, receipts and audit succeed or roll back atomically. An audit failure must
not leave an activated provider/config or a successful unrecorded result.

Admin tests/reindex have bounded lease recovery and expiration. Recheck current admin
role/account before sending or finalizing; lost authority terminates without sending.
Release concurrent reservations on terminal outcome; retain known/unknown cumulative
usage. No exactly-once upstream invocation guarantee. Races and stale workers cannot
publish duplicate attestations/index promotion or duplicate AI business results.

Provider output remains untrusted even after strict-schema validation. Keep existing
source grounding, duplicate detection, expert-review/PRACTICE_READY gates and all
assessment eligibility checks. Credential management does not grant LLM ability writes,
production calibration, source activation or expert approval.

## Supporting references

[OWASP SSRF prevention](https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html)
recommends allowlisting and accounting for DNS/address changes. The transport contract
above makes these project-specific requirements explicit.
[OWASP secrets management](https://cheatsheetseries.owasp.org/cheatsheets/Secrets_Management_Cheat_Sheet.html)
and [cryptographic storage](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html)
support separating keys from ciphertext, least privilege, auditable rotation and AEAD.
The repository's private-schema/RLS and restricted-login conventions remain authoritative;
no claim is made that Supabase-managed storage alone provides application secret isolation.

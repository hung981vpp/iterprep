# A5 Admin Web provider management

A5 is a Flutter Admin client over the merged A1-A4 control-plane contracts. No
provider/assessment engine, runtime routing, migration or deployment change is added.
A4 PR #19 merged at f55da628103a9f9dd5863a8424558361adbb9ec8 after exact approved
HEAD 5fb472712eeed7a3036cd2bc5cdadc54ad3fd16f and 16/16 Checks success. Main
Checks 49493396092 also completed successfully. CD had no opt-in variable enabled.

## Entry points and architecture

/settings redirects to /settings/ai. Riverpod observes the current account and Admin
API instance, GoRouter owns navigation and the existing Dio client reads the current
Supabase bearer per request. Expert-only accounts see a permission state before any
AI API read. Backend current-role checks/RLS remain the authorization authority.

The feature lives in admin_web/lib/features/ai_settings/{domain,data,presentation}.
Safe records retain only display allowlisted fields, repositories own endpoint/wire
contracts, and the command notifier guards busy/late-session completion. No direct
HTTP, provider SDK, browser-to-gateway call or local secret persistence is added.

| Admin route | Implemented behavior |
|---|---|
| /settings/ai | Independent Generation/Embedding summaries; current config/no-active; signed policy refs and readiness blockers; mismatched snapshot-epoch warning |
| /settings/ai/providers | Bounded pagination, purpose/state filters, revision list |
| /settings/ai/providers/new | URL/model/write-only API key first; collapsible protocol/credential options; exact policy reference and limits from the server; unavailable setup disables save and offers reload |
| /settings/ai/providers/:id | Immutable/masked metadata, current readiness, new revision/rotation, explicit test, impact-confirmed retirement and irreversible credential revocation |
| /settings/ai/configs | Current/history pagination, new DRAFT from a source config |
| /settings/ai/configs/:id | Safe refs/fingerprints, observed current comparison, read-only activation impact, rollback impact and new DRAFT; guarded activation after exact eligibility |
| /settings/ai/indexes | Derived index identity/space/coverage/evidence list, cursor by exact after ID |
| /settings/ai/indexes/:id | Immutable source memberships/hashes, usability, explicit quality acceptance and exact index/provider/check/permit draft binding |
| /settings/ai/reindex | Exact source scope; COPY_ONLY/MIXED/EMBED_ALL; explicit preview, counts and provider-call reservation; corpus hash pinned on submission; edits discard preview |
| /settings/ai/jobs | Manual exact-ID lookup of provider-test or reindex receipt |
| /settings/ai/jobs/:id, /settings/ai/builds/:id | Sanitized status/reason, reservation or call count/usage-known metadata, manual refresh; cancel test only when applicable |

The basic provider form leaves URL, model and API key blank. Technical selections
start with standard OpenAI-compatible bearer authentication, a new key and Chat
Completions (Embeddings for the independent embedding purpose). They are visible
in advanced settings and can be changed; these selections attest no verification
or activation. Policy identities and limits are taken from the verified current
security policy returned by `/policies/current`, never typed in or guessed. Missing,
untrusted or incomplete metadata disables save with a server-setup message and reload.
Conditional vendor/reuse/embedding controls remain available. The POST still carries
the exact reference/limits, and the backend revalidates them against current authority.
No model-discovery endpoint is invented and no browser request is sent to /models.

## Sensitive operations and evidence

New secrets use obscured, non-restored fields with suggestions/autocorrect disabled.
They clear after submission/error, cancel, logout, permission loss or disposal. Saved
credentials are always a fixed mask, never copied into a form. No key enters URLs,
preferences, screenshots, analytics, command-state errors or retained repository data.
A confirmation awaiting user input is invalidated if the account/API instance changes.

Mutations carry explicit idempotency keys. No hidden retries are performed. Retirement,
revocation and rollback first fetch exact impact; confirmation includes affected counts,
expires at the server deadline, and submits the token, acknowledged maximum and
If-Match operation-head ETag. The backend recomputes eligibility/epochs/impact. A
successful receipt does not imply current activation: data/readiness is refreshed.

A6.1 adds exact signed-acceptance verification and guarded activation commands.
Activation requires server readiness, fresh impact/If-Match and session-bound confirmation. Synthetic-contract results are labeled
as synthetic even if the original job requested LIVE_COMPATIBILITY. Compatibility,
semantic quality, expert review and operational activation remain distinct.

COPY_ONLY is a reuse request, not a new embedding claim. UI displays preview counts;
backend lineage, one-hop restrictions, source/equivalence withdrawal, quota/lease and
coverage guards remain unchanged. READY/AVAILABLE index is not AI activation. Quality
acceptance requires an explicit evidence reference and reviewed retrieval-policy hash;
the UI does not generate either. Operation replacement/recovery and historical
provider retirement semantics remain the merged Phase 9A/A4 behavior.

## Contract limits surfaced in the UI

Backend contracts are authoritative. These absent read contracts are shown as
unavailable, not fabricated or added in A5:

- No list/filter endpoint for provider-test history, capability-result matrix, raw
  provider output or detailed per-test token usage. Exact receipt/job-ID lookup works;
  revision/configuration history is server-paginated. No private history is cached in
  browser storage as a substitute.
- Policies expose signed refs/status, not editable documents, remaining quota, money
  budget or permit catalogs. Job reservation is displayed with its unit definition,
  never labeled actual spend or zero usage. Operator supplies exact permitted refs and
  limits; the server validates them.
- Safe operation detail omits some internal index/check/permit fields. The UI does not
  reconstruct them from names; the separate A4 draft-binding form requires exact refs.
- No server build resume/cancel or arbitrary index/space/equivalence mutation endpoint
  is added. Existing manual refresh/status, preview and build APIs are used.
- Index validation and index-operation-draft binding retain their existing backend
  command contracts; A5 does not claim new server receipt semantics for those APIs.

## Theme and accessibility

Reuse Warm Editorial tokens, Be Vietnam Pro, Cupertino controls, existing shell/cards
and account gating. Dynamic color resolution adds system/light/dark appearance; the
A5 theme control is memory-only. Layout uses wrapping controls and bounded text, no
animation-dependent operation, with visible labels/status words and scrollable forms.
Responsive widget coverage spans 375/768/1440px, both themes and text scale 1.5;
existing shell tests retain scale 2. No Mobile UI is changed.

## Validation and review artifacts

Run the portable Flutter environment, then in admin_web:

```powershell
. E:/DATN/xcross/portable-env.ps1
flutter pub get --enforce-lockfile
flutter analyze
flutter test --reporter expanded
cd ..
powershell -ExecutionPolicy Bypass -File scripts/build-admin.ps1 -Target local
```

The API tests exercise actual Dio request paths, purpose/state/cursor query shapes,
UUID validation, Idempotency-Key and If-Match, stable explicit replay keys, secret-safe
errors and account-switch response rejection. Shared synthetic ai_contracts.json is
validated against the backend Pydantic models and OpenAPI paths by
backend/tests/unit/test_admin_ai_wire_contract.py. No real credential, question bank
or learner data appears in those fixtures.

Widget tests cover no-read Expert denial, loading/503/retry/empty, masked/synthetic
states, logout clearing, impact cancellation, operation draft submission, exact
provider-test admission, COPY_ONLY preview invalidation/hash pinning and clearing
write-only credential inputs after a sanitized API failure. All previous Admin tests
remain, with the old Settings-placeholder assertion updated for the implemented page.

The screenshot test renders the real Flutter widgets against an isolated synthetic
HTTP fixture with Be Vietnam Pro/CupertinoIcons loaded; six PNGs are exported to
ignored tmp/a5-screenshots. They are review evidence, not a live backend or provider
acceptance. CI/full regression results and final exact SHA belong in the A5 Draft PR.
No production fake-provider switch or screenshot route is shipped in lib/.

Live provider/API/R2 integration, real credential rotation, real admin account browser
workflow and positive operational ACTIVE ai-v2 acceptance are NOT_RUN. A6 is a separate
authorized milestone. No Cloud/VPS/CD setting is changed. Rollback is reverting the
client feature/theme/API-header changes; there is no A5 database migration to reverse.

A6 preparation additionally binds job-cancellation confirmation to the captured session,
account, current Admin permission and repository. A new session for the same account
also invalidates the dialog; an old confirmation cannot cancel through the new session.
See [A6 preparation](provider-live-acceptance.md) for the separate live/activation gates.


## A6.1 guarded eligibility

See [verification/activation](ai-verification-activation.md). Provider details distinguish
UNKNOWN, VERIFIED_TEST and LIVE_COMPATIBILITY; the exact proof reference is masked-safe
metadata. Verification submits an existing signed SECURITY grant ID/ref, never a browser
PASS. Both verification refs are explicit in complete index/config binding. The activate
control is available only on server-eligible DRAFT, with scope visible and affected-count
confirmation. A new session invalidates a pending dialog even for the same account.
Operational live compatibility and activation remain NOT_RUN; isolated TEST is not live.

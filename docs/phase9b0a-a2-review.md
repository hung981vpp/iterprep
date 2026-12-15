# A2 F01-F04 review follow-up

This is an update to Draft PR #16, based on reviewed HEAD
863832f587dcf7eaf1fcb605a5188cca934f9419. It implements the four requested findings
only, not A3 or a runtime/provider compatibility claim.

| Finding | Implementation / proof |
| --- | --- |
| F01 | Schema-2 explicit grant scope; immutable UUID/authority identity across policies; lifetime call/unit reservations over existing jobs under quota fence. Tests reject alias/limit/fingerprint/actor/unit changes, cross-actor scope, policy replacement, cancellation/expiry/window resets. Native independent connections compete across pinned policy revisions and direct SQL admission. |
| F02 | One DB-generated proposed deadline, validated by pure service policy checks and guarded SQL, then persisted unchanged. Every pinned/current policy and permit must cover it. Exact equality/+1 microsecond cases and expired/revoked cases avoid wall-clock races; native coverage repeats every policy role. |
| F03 | Fixed safe reason codes; before/source/after refs and explicitly labeled fingerprints/epochs; atomic mutation/audit/receipt. No free-form reason/body/key persistence. Ingress denial telemetry is distinct from authorized domain audit. Existing audit-failure rollback assertions are preserved. |
| F04 | Source vs new draft UUID separated in guarded impact checks; indexed source FK and source_config_id DTOs; signed/current reference revalidation; immutable source and irreversible revocation. Positive rollback, source-identity call-path assertion and native revoke-before/after interleavings. ai-v2 activation remains blocked. |

Migration `20261215021153_ai_provider_review_guards.sql` is additive/local-test-only.
Budget schema 1 is retained as historical data but cannot authorize admission. No
scope or evidence is invented for old grants. The four upgrade tests preserve payload /
hash, owners/grants, nullable indexed lineage and fail-closed legacy registration.

Test entry points:

- backend/tests/integration/test_provider_review.py
- backend/tests/integration/test_assessment_native.py (appended review cases)
- backend/tests/integration/test_provider_configuration.py (existing assertions)
- backend/tests/unit/test_provider_configuration_crypto.py
- backend/tests/security/test_provider_configuration_api.py
- supabase/checks/provider-review-upgrade.test.mjs and the full invariants/RLS suite

Final exact SHA, PASS/FAIL/SKIP totals and CI job evidence are supplied in the PR and
new handoff manifest, rather than a self-referential source hash. Full backend and
native PostgreSQL results are distinguished from PGlite and focused local runs.

Historical VERIFIED/USABLE references used for rollback-positive fixtures are seeded
only by the trusted disposable test bootstrap, explicitly SYNTHETIC. Runtime still
cannot promote a DRAFT or use synthetic evidence to verify an operational provider.
No Cloud/VPS/R2/CD mutation, live request, UI/index implementation or automatic merge.

Known limits: A2 queues/reserves only; A3 execution/resolver/lease integration and A4
indexes remain unavailable. Actual provider compatibility/quality needs separately
authorized A6 acceptance. Unfinished jobs with old unscoped policies are not rewritten
or executed by this task. Operator policy import/key custody and log retention remain
operator responsibilities. Rollback/compatibility details are in the implementation
contract; no destructive database rollback is performed.

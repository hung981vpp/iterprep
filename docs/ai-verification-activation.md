# A6.1 - Guarded provider verification and activation

Status: implementation for review. Offline TEST activation is exercised through the
real guarded commands. Operational live compatibility, real credentials, provider
calls, production activation and hosted migrations remain **NOT_RUN**.
This extends [the approved live runbook](provider-live-acceptance.md), not the
measurement, diagnosis, learning or transport algorithms.

## Evidence and authority

`operation_configs` remains the shared routing authority. Operator-only signed SECURITY
registry documents can now include `provider_acceptances`; no second activation
registry or caller-provided PASS is introduced. An acceptance binds:

- Stable acceptance ID, exact provider ID/version/SHA/environment and credential ID.
- GENERATION or EMBEDDING purpose, TEST or OPERATIONAL scope, sorted Admin actor allowlist.
- Valid-from/until inside the signed policy window; authorization reference and explicit
  backend-access/data-use approval.
- Capability-review reference. Generation requires explicit strict-schema approval;
  Embedding requires explicit embedding-contract approval. These attestations require
  authorized review outside the probe; HTTP 200 or a single valid JSON cannot supply them.
- Two distinct persisted checks: PLAN and GENERATE, or EMBEDDING_SINGLE and EMBEDDING_BATCH.

Registration, signature/trust verification and CAS SECURITY head changes use the existing
operator-only CLI. Admins cannot upload a successful result to the verify endpoint.
The application independently validates trusted signing keys; SQL validates exact
persisted identities, current lifecycle and immutable references under the policy fence.
Direct access to the operator capability is not a substitute for signing-key custody.

Promotion derives an immutable proof from the terminal probe job and exact FINISHED
call ledger: actor, lease, provider/credential/candidate, suite/schema hashes, outcome,
reported evidence class, execution timestamps, pinned/admission/current call guards,
permits and signature references. Full job/call hashes bind the safe persisted evidence.
Legacy AUTO_V1 probes are not substituted for missing named capabilities. Generation
schema hashes are explicitly pinned to the accepted application contracts; a future
schema change requires a reviewed gate update and new checks, not backfill.

OPERATIONAL requires SUCCEEDED/probe_succeeded/LIVE_COMPATIBILITY. TEST requires the
actual worker's FAILED/synthetic_contract_only/SYNTHETIC_CONTRACT observations and an
explicit `test_` environment plus TEST provider revisions and TEST operation policy.
It does not turn a failed live test into success. Four offline probes never create a
successful LIVE_COMPATIBILITY job. A synthetic provider cannot promote OPERATIONAL.
The production adapter factory rejects TEST before transport/key use; only constructor-
injected synthetic adapters in isolated fixtures execute TEST. There is no production
fake-provider environment switch, no secret in proof/read DTO/receipt, and no new retry.

## Database and frozen configuration

Migration `20261215101000_ai_verification_activation.sql` adds one private RLS table,
`ai_provider_verifications`, and narrowly guarded functions. Proofs are immutable,
SHA-checked and unique per provider revision. Reverification/renewal needs a new
provider revision; an existing job cannot silently acquire a newer proof. No login,
real credential, policy, evidence, index or operation is provisioned by migration.

The exact existing index-binding request accepts optional generation_verification and
embedding_verification VersionRefs. Both are required to create a complete
`runtime_status=VERIFIED_V1` envelope. Legacy A3/A4 drafts retain `A6_REQUIRED` and remain
unactivatable. Complete envelopes freeze providers, checks, proof refs, execution budget,
per-purpose permits, index/space/corpus/equivalence, graph policy and source config.
Existing execution pins include the immutable operation SHA covering these extra fields.

Activation validates the complete typed graph policy; full source/corpus coverage,
quality/retrieval-policy hash, embedding representation/space/equivalence and original
producer lineage; both independent provider proofs; and current plus pinned SECURITY
and AI_EXECUTION budgets/subject permits through the proposed execution deadline.
OPERATIONAL indexes cannot use legacy original vectors without producer verification.
Producer approval must precede production and remain valid at production; auth-only
retirement does not fabricate or replace provenance. Revoked/integrity-invalid lineage,
source withdrawal, operation replacement and evidence withdrawal remain blockers.
Historical signature validity is checked separately from today's call authorization.

The guarded activation transaction uses lock order policy (247,9), source (247,8),
evidence (247,5), prerequisite (247,1), followed by existing row/quota locks. Retirement
uses the same policy fence. Exact impact token, target fingerprint, policy/catalog/
operation epochs, maximum affected count and If-Match are rechecked. Only DRAFT can
become ACTIVE, via the Admin command; direct INSERT ACTIVE remains forbidden. Old
ACTIVE becomes RETIRED in the same transaction. Audit and idempotency receipt failure
rolls everything back. Replay checks current Admin permission before returning its
immutable successful receipt, even if current lifecycle has subsequently changed.

No external request holds these locks. Worker preflight, runtime authorize/inspect,
transport deadline and finalize retain accepted lease/quota/revocation semantics.
Quota and claim guards read the nested ai-v2 policy after checking the exact frozen
snapshot. Job creation timestamps and deadlines use one server-owned instant, without
extending an existing deadline or lease. Expired or revoked authorities cannot authorize
another call; an already sent request cannot be retracted.

## Admin API contract

All routes are under `/v1/admin/ai`; existing Admin authorization and error normalization
apply. Reasons are bounded syntax inputs but only safe reason codes/references are audited.

| Route | Required contract | Result |
|---|---|---|
| POST provider-versions/{id}/verify | Idempotency-Key; `{security_policy_ref:{id,version,sha256,environment}, acceptance_id, reason}` | VERIFIED plus exact verification_ref and data_scope; no keys, raw report or provider body |
| POST index-operation-drafts | Existing exact binding plus both optional verification VersionRefs (both mandatory for a complete draft) | DRAFT only; no automatic activation |
| GET operation-configs/{id}/impact?action=ACTIVATE | Current Admin, exact target | Counts, bounded token, expiry, epochs and operation-head ETag |
| POST operation-configs/{id}/activate | Idempotency-Key, If-Match; `{confirmation_token,acknowledged_maximum,reason}` | ACTIVE only after all guards; prior ACTIVE retired atomically |
| GET provider-versions/{id} | Existing safe projection | UNKNOWN / VERIFIED_TEST / LIVE_COMPATIBILITY, optional verification_ref and data_scope |
| GET readiness / operation readiness | Existing exact server-owned refs | Computed ready_for_activation / ready_for_new_work; no unconditional unavailable after complete eligibility |

The exact index-draft URL follows the existing RAG router; no new endpoint is invented.
Domain failures remain `configuration_not_eligible`, `operator_policy_unavailable`,
`policy_reference_mismatch`, `impact_changed`, `idempotency_conflict`, `forbidden` or the
existing sanitized database error. Readiness is an observation, not authorization.
`can_queue_live_test=false` without a proposed exact request is deliberately conservative;
`test_admission_configured` indicates bootstrap policy presence, not spending permission.
Retired configs can be assessed for rollback eligibility, never used for new work.

Admin Web adds exact signed-acceptance verification and guarded activation. TEST and
operational scope are visible. Activation requires a server-eligible DRAFT, fresh impact
and explicit confirmation. Account, session, repository or permission changes invalidate
confirmation. No browser provider call or stored-secret display is added. Config replacement
may invalidate running jobs or plan usability under Phase 9A; users use the existing recovery
flow and confirm a new plan. It does not rewrite an old confirmed plan or ability result.

## Privileges and rollback

`tn_operations` can invoke Admin-guarded verify/activate commands and read safe proof
metadata. `tn_ai_config_owner` inserts immutable proofs through guarded commands;
`tn_rag_index_owner` validates internal references. Existing tn_agents/tn_learning
historical interface remains read-only and narrow; no credential/call-ledger mutation
or generic runtime authority is granted to learning. Anonymous/authenticated/service_role
have no proof access. No runtime identity gains broad UPDATE or migration privileges.

Rollback is forward-safe: stop new admissions under operator policy, replace/retire the
current config through reviewed lifecycle commands, retain proof/audit/receipt/history
and encryption versions. Eligible rollback creates a fresh DRAFT from the actual source
with all index/check/equivalence refs; it cannot resurrect revoked credentials or auto-
activate. An older binary cannot interpret VERIFIED_V1 and must fail closed. Do not drop
proofs referenced by immutable configs or run destructive down SQL. Deployment rollback,
Cloud application and database restore require separate operator authorization.

## Offline acceptance evidence

Fixtures register real signed TEST policies, queue actual probe jobs, run bounded fake
adapters, consume exact failed-synthetic probe results, verify via Admin commands, build
and quality-accept a synthetic index, create a complete draft, then activate. The end-to-
end case performs query embedding/retrieval and generation through immutable managed
pins and finalizes PLAN_DRAFT; assessment state is compared before/after for equality.
No root insert of VERIFIED/USABLE/LIVE success or disabled trigger creates this path.

Regression includes incomplete/mismatched/expired/revoked/synthetic operational evidence,
production factory TEST rejection, immutable proofs, receipt replay, audit rollback,
legacy envelopes, historical retirement and learning recovery assertions. Native CI
uses separate real restricted connections with controlled advisory-lock interleavings:
concurrent activation has one winner, withdrawal-before/after activation is ordered,
and audit failure restores both prior head and receipts. Local PGlite is not native
PostgreSQL concurrency evidence. Actual counts and exact HEAD are recorded in the PR.

Live readiness remains blocked pending exact owner/provider/backend/data-use/spending
approval, independently selected Embedding provider, real eligible persisted probe evidence,
source/index quality and operational permits. Semantic AI quality is a separate evaluation.
The initial Generation candidate remains Xingchi Responses / gpt-6-luna; no default or
compatibility claim is inferred. Nothing here authorizes production activation.

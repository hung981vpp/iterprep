# Deployed API c09bb7e: six-migration compatibility assessment

Status: **source-based synthetic rehearsal PASS; exact image NOT_RUN; Cloud rollout NO-GO**.
This assessment supplements the [rollout plan](cloud-migration-rollout-plan.md) and
[immutable-input manifest](cloud-migration-rollout-manifest.json). It is not migration,
backup, role-provisioning, image-pull/restart or deployment authorization.

## Observed identity and verification boundary

Operator supplied Docker metadata/process inspection:

| Field | Evidence |
| --- | --- |
| Container | iterprep-iterprep-api-1, Up 5 days (healthy) |
| Image | ghcr.io/hung981vpp/iterprep-api-private@sha256:d6f973b7fb908f5090edd6c5605e767c752525955986d151b311ac8624a34583 |
| Image ID | sha256:d6f973b7fb908f5090edd6c5605e767c752525955986d151b311ac8624a34583 |
| OCI source revision | c09bb7e4609b03d8a1ef2548515ea0ba39ff66e5 |
| Created | 2026-12-11T05:39:15.275966772Z |
| Process inventory | One API container; no ai_worker.py/provider_worker.py or named IterPrep worker/maintenance timers observed |

No direct VPS access was made. No environment, .env, credential or resolved Compose
configuration was read. Labels establish the operator's source association; image bytes,
local modifications inside the running container and configured module availability
were not independently inspected. Absence of named workers is a point-in-time observation,
not proof that queues are empty or no external caller exists.

Static Git checks establish that this source is an ancestor of approved rollout source
0f24c8a88471868a08586dfd606ff0b9335f3651. It contains **18 migrations**, ending at
20261211013933_learning_temporal_recovery_review. All 18 exact Git blobs are unchanged
in that approved source. The six manifest entries are the entire migration-file delta;
this does not prove the Cloud's recorded 18 have identical applied definitions.
Selected old Python source hashes are pinned in the manifest. Source was read, not run.

## Per-migration assessment of the old API

Each row assumes preceding migrations committed successfully, source/ACL prerequisites
match, and old operational configuration/data are preserved. These are static findings,
not six runtime PASS results.

| Migration | Old-source compatibility path | Conditions and risk |
| --- | --- | --- |
| 20261211142752 A2 | Adds nullable receipt integrity field and nullable provider references to operation_configs. Old Learning/Agent writes name receipt columns; old Agent selects id/version/settings, not a positional full-row contract. ai-v1 bypasses ai-v2 activation branches. | New operation epoch trigger runs for all config mutations through its definer owner. Verify owner, EXECUTE and RLS rather than assuming a nullable-column addition is sufficient. Unique audit replay index must accept existing data. Receipt/config DDL and audit index can block API traffic. |
| 20261215021153 A2 review | Adds nullable ai_source_config_id; replaces provider/budget admission and configuration guards introduced by A2. Old API does not call those guarded entry points. No new legacy receipt requirement. | Preserve existing ai-v1 config and role memberships. Exact named constraints and signed historical policy compatibility still require preflight. Do not create permits or replace policy during schema rollout. |
| 20261215041037 A3 | Old Agent explicitly inserts ai_runs(id,goal_id,kind,request_data,model_config,reserved_budget,deadline_at). New provider columns remain NULL; pin trigger accepts a fully NULL legacy binding on insert/update. | Partial bindings are rejected; do not backfill a subset. ai_runs DDL/index building can block reads/writes. Old worker is not a managed worker and must not be used for ai-v2. |
| 20261215053458 A4 | New derived tables do not replace source_chunks.embedding. Old RAG still filters exact embedding_model and ACTIVE source versions. persist_ai_candidate(uuid) is replaced with a wrapper retaining its name, signature, old owner and tn_agents grant; NULL execution pins delegate to the old sink. | The rename/replacement is in one transaction; other sessions must not be treated as able to use a half-created wrapper. It can still wait/fail around DDL; rehearse calls and ACLs. Restrictive tn_rag policies preserve source rows without private_media_id, but managed-source rows are owner-scoped. Confirm legacy metadata has no unexpected marker and do not route old code to managed sources/indexes. |
| 20261215101000 A6.1 | Adds verification proofs and wraps A4 rag_* functions. Old source does not call rag_config/rag_provider/rag_guards/rag_original_lineage; it queries legacy tables directly. Old NULL-pin candidate calls still reach the legacy sink. | No automatic provider/config activation or evidence insertion. Keep operation selection on ai-v1; the old strict AIPolicy cannot parse ai-v2. Verify final wrapper ownership/ACL and pin trigger, not just their names. |
| 20261216040000 Admin | Adds console_read/console_command with identity/withdrawal fences. Old API has no calls to these functions. No measurement or legacy content columns are removed. | New Admin functionality is not delivered to the old container by a DB migration. New commands, new logins and hosted activation stay unused. Check the final restricted grants/RLS. |

## API continuity: process health versus DB service

- /health at this revision only returns process liveness; it performs no DB check.
  It can remain HTTP 200 while /me, /goals, Content or Learning fail.
- Identity still reads public.profiles/user_roles; goals/catalog and existing learning/
  assessment contracts use retained tables/columns. None of these six migrations
  changes ability algorithms, published results or framework thresholds. Static paths
  are preserved; Cloud predicate/grant drift or missing DSNs can still produce 503.
- main.py constructs each DB module only when its own DSN exists. The reported three
  LOGIN identities are necessary for Identity/Learning/Content but do not prove that
  this container has working connections. Other NOLOGIN/absent identities remain
  unavailable until separately provisioned; migrations alone do not enable them.
- Database transactions have a **5-second statement timeout**, a 5-second pool wait,
  max_size=4 per module and prepare_threshold=None. Automatic server prepared statements
  are disabled, reducing that specific cached-plan risk; it is not a general DDL safety
  guarantee. No pool restart is assumed necessary or authorized by this assessment.
- New managed configuration is incompatible with the old strict ai-v1 policy parser.
  Do not activate it or mix new execution pins into legacy runs. Existing v1 policy,
  source registry, vectors, histories and immutable receipts must remain unchanged.
- No observed workers reduces competing background work, but old RAG ingestion/retrieval
  can call embedding synchronously if configured. API requests can also enqueue AI jobs.
  Do not infer zero provider traffic, empty reservations or no writers from process
  inspection. No such endpoint was invoked here.

The old container can provisionally remain running; **uninterrupted API availability
is not established**. ALTER TABLE can hold ACCESS EXCLUSIVE locks and block reads as
well as writes; ordinary CREATE INDEX blocks writers. Locks can remain until the file's
COMMIT, including while later statements in that file run. Lock wait queues can also
stall traffic. See [PostgreSQL 17 locking](https://www.postgresql.org/docs/17/explicit-locking.html)
and [ALTER TABLE](https://www.postgresql.org/docs/17/sql-altertable.html).
Do not estimate downtime from SQL file size or the absence of a table rewrite.

Recommended rollout posture, requiring separate operator approval: a bounded maintenance
window, drain business writes/long transactions and AI/RAG initiation, inspect queues,
use reviewed lock/statement timeouts for the migration session, and stop on timeout.
Read-only requests may still fail during DDL. Do not kill blockers, change connection
settings, retry mutations with a fresh key, or edit migrations automatically.
The exact timeout values and duration need isolated rehearsal evidence before GO.

## Recovery by actual committed state

| Failure point | Recovery proposal; not executed |
| --- | --- |
| Before any file COMMIT | Abort the failed transaction; verify catalog and history match the original 18. The old container/image stays as-is. A lost COMMIT acknowledgement requires inspection, not an assumption of rollback. |
| After A2 or A2 review | Stop at the verified committed prefix. New nullable fields/objects can stay; old receipt/config paths remain conditional on tested guards/ACLs. Keep ai-v1 and its existing configuration. |
| After A3 | Leave provider references NULL for old jobs. Preserve committed call-ledger/role history. Do not patch rows to pass pin guards or start managed workers. |
| After A4 | Keep the committed wrapper plus its _legacy sink together. Do not manually rename/drop either or reverse only its grants. Verify old restricted-role sink invocation in the rehearsal. |
| After A6.1 or Admin | Additive proof/console functions may stay unused by the old API. Keep all new policy/provider activation disabled. Verify final legacy paths before ending maintenance. |
| Catalog/history mismatch or old API incompatible | Stop writes under the approved incident process; inspect actual commit state. Prepare a reviewed forward fix, or separately authorize full recovery from the tested backup/PITR point. No blind repair/history rewrite or destructive down migration. |

A later application rollback to this digest does **not** roll back PostgreSQL schema,
receipts or data. Today it is already the running digest: there is no new image to
revert, and no pull/restart is needed for this planning task. Preserve its immutable
reference and cached image under operator custody for a future authorized rollout.
No automatic image rollback can undo a committed migration. Backup restore has separate
RPO/downtime/Auth/credential implications; preserve the rollout plan's recovery approval.

All six files contain explicit BEGIN/COMMIT. Previous files cannot be rolled back by
failing a later one; runner history recording must be verified separately. After any
failure reconcile the exact schema/history prefix before a retry, without inventing
applied registry entries or removing committed history.

## Remaining gates and proposed isolated checks

1. Supplemental READ ONLY catalog/security/ownership/collision checks and aggregate
   queue/reservation/managed-marker state. No new Cloud inspection was executed here.
2. Approved encrypted backup coverage and isolated restore rehearsal, including Auth,
   custom role structure, immutable histories and migration registry. No real-data
   backup was taken; do not copy private sources/banks into a public fixture environment.
3. Separately approved exact-image rehearsal using synthetic/sanitized legacy data,
   PostgreSQL 17 with matching extensions and restricted logins. Verify before rollout,
   after each of the six committed prefixes, and after all 24 migrations:
   - process health versus real Auth /me, goals/catalog and Content/Learning reads;
   - existing receipt replay/conflict, including interrupted/lost-ACK behavior;
   - old legacy ai_runs inserts/updates with all new pins NULL and no policy mutation;
   - sink wrapper delegation, exact grants and withdrawal/duplicate handling, without
     a live provider or a real-bank/expert approval;
   - legacy RAG source visibility/vector registry and no unapproved managed-source use;
   - DDL contention/timeouts plus failed-file rollback and runner-history reconciliation.
4. Operator authorizes the exact six migration hashes, runner, authority, target,
   maintenance controls and recovery plan. Role provisioning and runtime rollout remain
   separate approvals, not consequences of this static compatibility result.

Current conclusion: no removed legacy interface was found in the examined paths, but
zero-downtime and actual old-image/Cloud compatibility remain **NOT_VERIFIED**. Do not
apply migrations based solely on source ancestry or the healthy container observation.


## Original static follow-up validation (historical)

Static checks: 18/18 baseline Git blobs identical; 6/6 pending migration hashes/lengths
and BEGIN/COMMIT envelopes verified; 9/9 selected old-source hashes verified; approved
source ancestry and exact migration delta verified. Manifest's existing migration fields
are unchanged. 71 local documentation links resolved across the plan, this assessment
and implementation status. Ruff check and format check passed (207 unchanged Python
files); git diff whitespace/scope checks passed. No application, database, DDL lock or
actual-image runtime test was run in this documentation-only follow-up.


## Authorized native synthetic rehearsal update

[Dashboard guide and evidence](cloud-rollout-dashboard-guide.md) now add native PG17.12
and vector0.8.2 source-based validation: baseline18 plus six committed prefixes PASS,
35 HTTP projections, receipt replay and old candidate sink at all seven states, six
pre-COMMIT fault rollbacks, history-gap detection and restricted grant checks. All
25 generated operator blocks ran READ ONLY locally. Held-open A3 DDL caused a real old
service DB timeout, confirming the availability risk. These are synthetic principal/
provider/credential-free fixtures; exact Docker image and live Supabase Auth/TLS are
NOT_RUN. Production compatibility and migration approval are still pending the other
rollout gates. Earlier static-only observations above are retained as historical evidence.

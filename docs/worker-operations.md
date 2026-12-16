# Worker and ingestion operations — Phase 9A

## Scheduling and configuration

The API starts no worker. scripts/ai_worker.py supports one owner, one bounded scheduler tick,
explicit --scheduler --loop, or --maintenance-only. No daemon/service is installed. SIGINT/
SIGTERM stops scheduling; queued work checks the event and in-flight bounded requests finish/
fail before pools close. Sent external requests cannot be recalled or guaranteed exactly once.

Scheduler bounds batch 1..100, concurrency 1..16, polling 0.5..60 seconds. Every tick waits,
including idle. Ingestion maintenance uses a source try-lock: a busy live worker yields a
zero-cleanup batch, retried at the next scheduled tick, rather than blocking queue enumeration. SKIP LOCKED/lease/token and Phase-8 preflight/finalize guard execution. Safe
owner enumeration returns UUIDs only; multiple schedulers may enumerate one owner but only
one claim wins a job. No DB transaction/lock spans provider/storage network calls.

Configure AGENTS_DATABASE_URL and MAINTENANCE_DATABASE_URL with dedicated TLS verify-full
logins, credentials and explicit accepted policies. ModuleDatabase validates NOINHERIT,
non-superuser/non-BYPASSRLS login with exact capability. .env.example has blank values.
Operator examples only; these were not run against production:

```powershell
backend/.venv/Scripts/python.exe scripts/ai_worker.py --maintenance-only --batch-size 20
# Requires separately authorized live budget, policy and credentials:
backend/.venv/Scripts/python.exe scripts/ai_worker.py --scheduler --loop --batch-size 20 --concurrency 2 --poll-seconds 2 --allow-live-provider-cost
```

## Least-privilege maintenance

20261210140405_ai_worker_maintenance.sql adds tn_ai_maintenance and its dedicated single-role
login. It has no table SELECT/UPDATE or context/answer access, only fixed functions returning
owner IDs or terminalizing invalid work. The audit trigger narrowly recognizes the built-in
privilege-checked role for FAILED ai_runs/source_versions, recording a truthful processor.
A caller-set custom GUC cannot impersonate this role. No service_role/BYPASSRLS is used.

Cleanup covers expired QUEUED/RUNNING deadlines, locked/role-revoked owners, noncurrent goals,
retired/replaced pinned configs and expired ingestion leases. NULL/out-of-range batches fail.
Job crash recovery reclaims expired leases with bounded attempts; preflight rechecks current
context/evidence/registry before execution. Invalid jobs terminalize with zero provider calls.
Invalidation during a sent external request may still incur cost; finalize rejects stale/
unauthorized results. Historical terminal rows and immutable creation receipts are unchanged.
Terminal lifecycle releases concurrent reservations, not rolling usage. Operators must actually
schedule cleanup; timestamps alone do not free stale RUNNING capacity. Unexpected errors surface.

## Independent ingestion quota

20261210140450_source_ingestion_quota.sql adds the only new table,
source_ingestion_reservations. ai_runs generation budgets do not cover embeddings. One ledger
row per attempt preserves rolling charge, retry lineage and unknown crash usage; source's
latest mutable processing_meta lease cannot represent this. source_id is derived from immutable
ingestion receipt, intentionally without FK to a source created after storage; media/config/
owner FKs and receipt/immutable guards protect identity.

Explicit source_ingestion/ingestion-v1 policy declares purpose/acceptance/evidence, bytes/chunks,
rolling window, reservation units, owner/global window/concurrency, max attempts and lease.
Units are operator admission budgets, not hardcoded money/token prices. Missing policy blocks
paid ingestion; embedding dimension/model registry remains checked.

Reserve before storage/embedding. Completed same-key replay is free. Failed/expired retries
create separately charged bounded attempts. They stay in rolling sums; only concurrent capacity
is released. Known tokens are recorded where available; crash/timeout usage is unknown and
actual_cost_known=false. This is conservative admission accounting, not provider billing
reconciliation or a guaranteed monetary cap.

```mermaid
stateDiagram-v2
    [*] --> RUNNING: quota reserved before external work
    RUNNING --> SUCCEEDED: lease/policy valid; atomic source and chunks
    RUNNING --> FAILED: classified failure
    RUNNING --> EXPIRED: lease/owner cleanup
```

Lock order: policy9 -> source8 -> quota (generation3, ingestion10); source reservation fence81
precedes ingestion10, and quota10 is acquired before expiring an old attempt row. Source writes
also take a statement fence before PostgreSQL row locks. Short pre-embedding preflight checks
owner, exact policy/lease and registry; retirement before this point prevents a paid call. Maintenance functions use separate short transactions so generation locks
do not enter ingestion cleanup. Finalize rechecks exact policy/lease; source READY/chunks/ledger
success commit atomically. Crash cannot partially activate a source; activation remains expert.

## Rollback and enablement

Disable new paid ingestion/generation before older app code, which lacks ledger guards. Drain/
fail active work; preserve usage/history/receipts. Reverse grants/functions only with matching
audited migration, never by deleting populated evidence. Migrations here are local/CI only.
Production scheduling/monitoring, policy/budget review, billing reconciliation, TLS provisioning
and live storage/provider tests remain operator work. Live OpenAI/R2 NOT_RUN; no VPS/Cloud change.


## Managed-only CLI composition (9B.7)

scripts/ai_worker.py requires its Agents capability, not an ambient legacy key.
OPENAI_API_KEY is optional at startup: only a nonempty explicit value constructs
OpenAIProvider. ai-v2 resolves exact immutable pins through ManagedAdmission; no
fallback. ai-v1 without that adapter fails provider_resolution_unavailable at per-job
resolution. Scheduler Maintenance DSN, execution authorization, quota/lease/policy/
revocation and source guards are unchanged. See [runtime readiness](runtime-readiness.md)
for process configuration and operator approval boundaries. No live worker was run.

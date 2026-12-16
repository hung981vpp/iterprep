# Supplemental Dashboard checks and isolated rollout rehearsal

Target **yfckoueypahwxajjhqmb / postgres**. This guide is not Cloud execution or
migration approval. No hosted query, backup, provisioning, provider request or VPS
change was performed. Gemini, .vscode and optimized CI remain untouched.

## Run one independent block at a time

Use [preflight SQL](operations/cloud-rollout-preflight.sql) before any migration and
[postflight SQL](operations/cloud-rollout-postflight.sql) only after a separately
approved rollout. Select one complete `-- BLOCK ...` through its `ROLLBACK;`, including
BEGIN REPEATABLE READ READ ONLY and the local 10-second statement timeout. Run blocks
in order; send the result of each before moving past a STOP condition. Do not run an
individual SELECT outside its transaction. On error, execute ROLLBACK if Dashboard
leaves the transaction aborted. Do not remove the timeout to force a slow check through.

Every block has EXPECT and STOP comments. Fingerprints are source-derived expectations,
not a claim that Cloud currently matches. The queries return schema metadata, discrepancy
objects and aggregate counts only. Function bodies, stored policies/configurations,
ciphertexts, source contents, private media keys, questions, answer keys and learner
records are not selected. No guarded business or provider function is invoked.

Metadata is compared to [expected catalog](operations/cloud-rollout-expected-catalog.json),
generated on isolated PostgreSQL17 from exact Git/LF migration bytes. ACL/owner/default/
function fingerprints are strict: harmless-looking differences also require review.
Formatting, a different applying owner or platform-specific grants can cause a mismatch;
never auto-normalize it away or apply grants to match the fixture. An error means no
certificate was produced, not zero mismatches. Stop rather than narrowing query scope.

## Per-block acceptance and STOP conditions

| Block | Purpose | Expected / result | STOP |
| --- | --- | --- | --- |
| P01 | Target and prerequisite objects/extensions | Dashboard project exactly as above; postgres, read_only=on, PostgreSQL17; registry, ingestion table, ai_runs present; vector0.8.2, pgcrypto1.3 | Wrong target, missing prerequisite, different extension/version or any error: no later blocks or migration |
| P02 | Exact baseline version reconciliation | recorded=18, pending_recorded=0, missing=0, unexpected=0 against the exact reviewed 18-version set | Any difference, including a partially recorded prefix; inspect history/catalog, never repair automatically |
| P03 | Pending role/table/index-name collision | Zero rows; covers 9 role names, 12 tables, 71 explicit indexes and 90 actual new indexes including implicit constraint indexes | Any row is a collision requiring review; never assume IF NOT EXISTS or overwrite |
| P04 / V02 | Identity attributes and capability memberships (API LOGIN intentionally not changed) | 15 / 24 | mismatch_count=0 |
| P05 / V03 | Function identity, owner, SECURITY DEFINER, search_path, definition MD5 and ACL | 69 / 146 | mismatch_count=0 |
| P06 / V04 | Table owner, RLS/FORCE RLS and table ACL | 36 / 48 | mismatch_count=0 |
| P07 / V05 | Index identity, owner, validity/readiness and definition MD5 | 130 / 220 | mismatch_count=0 |
| P08 / V06 | Column type, nullability and default fingerprint | 313 / 517 | mismatch_count=0 |
| P09 / V07 | Constraint definition fingerprint and validation | 275 / 441 | mismatch_count=0 |
| P10 / V08 | Policy roles, command, permissiveness and USING/WITH CHECK fingerprints | 99 / 183 | mismatch_count=0 |
| P11 / V09 | Exact column ACL entries, including grantor/grant option | 17 / 82 | mismatch_count=0 |
| P12 / V10 | Trigger enablement and definition fingerprint | 87 / 103 | mismatch_count=0 |
| P13 | Ingestion reservation / AI queue / source-marker aggregates | running, expired-running, active/expired AI, private_media_id marker and duplicate replay groups all 0 for a drained rollout; historical ingestion reservations may be nonzero | Any nonzero active/expired/marker/duplicate count: stop and obtain a separate drain/recovery decision. Historical reservations must remain charged/preserved |
| V01 | Exact final migration history | recorded=24, pending_recorded=6, missing=0, unexpected=0; verify P01 target again | Any history/catalog disagreement: stop, no blind registry edit or migration retry |
| V11 | Same safe aggregates after rollout | No newly active job/source-marker/duplicate; historical counts unchanged with writes drained | Unexplained business-count change or outstanding work requires incident review |
| V12 | New control-plane data remained empty | All seven aggregate counts 0: provider jobs/calls/providers/credentials/verifications/indexes/equivalences | Nonzero implies unplanned bootstrap/execution; stop and investigate, do not delete it |

For every P04–P12 / V02–V10 pair, expected_count and actual_count must match the table
above, mismatch_count must be zero and mismatches must be `[]`. Any missing/extra row,
changed owner/security/search_path/ACL/policy/column/default/index/constraint/trigger is
STOP. Object owners are references to expected source owners, not credentials. API
LOGIN status is deliberately outside the catalog equality because provisioning is a
separate approval; continue using the original runtime-identity inventory for LOGIN,
NOLOGIN, expiry and membership checks. Internal owner/capability roles must remain
NOLOGIN and non-elevated. No new login is provisioned by these checks.

Separate blocks deliberately do not share a single long snapshot. Keep the migration
window drained and operator-controlled; record execution order/time. If concurrent DDL,
policy changes or business writes occur, stop and repeat the affected evidence set.
Completing these queries alone does not authorize the rollout or certify runtime login
connectivity, grants under every business path, backup recoverability or content readiness.
After final schema/security evidence, use the separately approved readiness SQL; do not
publish framework/configuration or seed operational questions to remove blockers.

## Automatic inventory and regeneration

[scripts/cloud_rollout_catalog.py](../scripts/cloud_rollout_catalog.py) validates the
six pinned Git/LF hashes, extracts CREATE FUNCTION names and explicit ALTER FUNCTION
RENAME targets, checks their presence against the real isolated final catalog, and
regenerates both SQL files deterministically. Names include digits (ai_v2), complete
signatures are captured from PostgreSQL, and a rename cannot scan across a semicolon.
The result covers **80 final names and all six rename targets**, including rag_ingest,
persist_ai_candidate_legacy, rag_config_core, rag_provider_legacy,
rag_provider_history_legacy, rag_guards_core and rag_original_lineage_core.

The explicit-index list is combined with the final-minus-baseline catalog so implicit
PK/UNIQUE indexes are not missed. This is 71 explicit names / 90 new catalog indexes.
No migration bytes, hashes or schema are changed by the generator.

    backend/.venv/Scripts/python.exe scripts/cloud_rollout_catalog.py --check

Without --check it writes only the two prepared SQL documents. Use the same script
with Python on Linux. Shallow CI checkout is supported: HEAD migration blobs must match
the accepted manifest hashes; no network fetch is needed by the generator tests.

## Actual source-based rehearsal

[Sanitized result](operations/cloud-rollout-rehearsal-report.json) and
[SHA-256 evidence manifest](operations/cloud-rollout-evidence-manifest.json) record PostgreSQL
17.12 and pgvector0.8.2, seven committed states (18,19,20,21,22,23,24), 35 legacy HTTP
projection successes, receipt replay at every state, legacy ai-v1 candidate sink behavior
and restricted-identity grant checks. All six injected pre-COMMIT failures rolled back
their catalog changes and left prior history intact. Unchanged migration bytes were
then committed and history/schema gaps were detected before modeled history recording.
A3 DDL held open in one connection caused the old service's read on another connection
to hit its five-second statement timeout. This confirms a maintenance window is needed.
All 13 preflight and 12 postflight blocks executed individually READ ONLY on native PG17.

The harness exports tracked source and synthetic fixture Python from deployed source
**c09bb7e4609b03d8a1ef2548515ea0ba39ff66e5**, into ignored tmp. A fresh subprocess has
only OS bootstrap environment variables and runs from that snapshot with no .env.
It uses the old transaction and service implementations, six separate restricted API
identities in a disposable loopback cluster and a local fake provider. Existing validation
and activation triggers are not disabled. Fake generation/citations and expert fixtures
are synthetic-only, not operational/live evidence. No new provider, managed proof or
ai-v2 configuration is activated. Public source fixtures are not stored question banks.

Re-run only against an **empty disposable PostgreSQL17 cluster** already running on
127.0.0.1:55434 with database postgres, a test-only administrative bootstrap identity,
and vector0.8.2 available. Local trust authentication must be confined to loopback;
never repoint the command or copy a real DSN/credential. No project .env is used:

    backend/.venv/Scripts/python.exe scripts/cloud_rollout_rehearsal.py --disposable --output tmp/pr34-new-run --write-catalog

Use the backend dependency environment. A second run needs a fresh isolated cluster,
not reset of an existing project. --write-catalog replaces only the generated metadata
fixture locally; inspect diff and rerun the generator and regression tests afterwards.
The first development attempt used a test pool with psycopg auto-prepare, hit cached-plan
invalidation at A3, and was corrected to deployed source's prepare_threshold=None.
That attempt's evidence is preserved in ignored tmp/pr34-first-attempt.json; no assertion
or backend/migration behavior was weakened to pass. New parser/format tests were corrected
before the final regression run, without changing earlier accepted assertions.

## Limits and remaining gates

- Exact-image rehearsal **NOT_RUN**: Docker engine API remained unavailable; existing
  GHCR image access/authentication was not tested or obtained from credentials. No app
  image was pulled, no live/hosted system changed. Source-based results use the current
  local venv, not a claim about the deployed image's dependency lock or installed bytes.
- HTTP tests use a synthetic authenticated principal, not live Supabase OAuth/JWKS.
  Isolated trust connections do not certify production TLS/login connectivity.
- History recording is a clearly labeled model in the synthetic registry. The test
  exposes the explicit-COMMIT gap; it does not establish installed Supabase CLI's
  schema/history atomicity. A separately approved actual-runner rehearsal remains needed.
- Cloud catalog/predicates, queued work, backup/PITR and restore coverage remain unverified.
  Source-based success and merging this PR do not authorize Cloud migration, real-data
  backup, password changes, role provisioning, provider execution or deployment.

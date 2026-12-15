# Backend CI parallelization

Scope: CI orchestration/tooling only. Application code, tests/assertions, migrations,
accepted research engines and production/CD settings are unchanged. A2 was merged
as `8e7e0d7ae96cfe440ddf8bf3dcda058f4bdab774`; this is a separate review PR.

## Baseline and measurement

Reference: [Checks 49452827288](https://github.com/hung981vpp/iterprep/actions/runs/49452827288),
HEAD `b91846a94a4cb44b0c0bb20b4df643f8eed820bf`. Public run metadata is retained in
`.github/ci/backend-baseline-49452827288.json` (no credentials/private fixtures).

- Full backend: 1005 PASS, including 91 native PostgreSQL cases; pytest 547.63s.
- Separate real offline DNS/TLS sockets: 19 PASS. Database/RLS: 67 PASS.
- Backend job start-to-end: 627s; workflow-created-to-backend-gate: 631s.
- Whole Checks workflow: 676s, including the image build/health dependency.

Module cost estimates come from timestamped terminal progress, not exact per-test
profiling. Whole modules are assigned deterministically using longest-estimated-first
scheduling into four general shards; the native module stays in a fifth shard.
Unknown/new test modules are always included with a conservative fallback estimate.
Approximate current test-time loads: 83.24s native; 116.86s per general shard.
These estimates are not measured optimized wall-clock results.

The target is at least 50% reduction in both created-to-backend-gate and whole-workflow
wall-clock time. Benchmark output must come from a completed successful optimized run.
Queue time, setup, artifact transfer, aggregate gate and image checks count; parallel
job durations are never summed and mislabeled wall-clock. Cache warmth/runner load
can differ. A single observation is not a universal performance guarantee.

## Execution and isolation

`backend-tests (0..4)` collect the same full pytest inventory, then execute disjoint
whole-module partitions. No xdist, fixture rewrites, assertion changes, markers that
remove tests, or within-module reordering. All existing tests remain discoverable.

Each GitHub-hosted job has its own filesystem/process tree. Shard 0 alone starts an
explicitly disposable loopback pgvector/PostgreSQL 17 service with the existing native
fixture opt-in. Its real multi-connection tests, roles, trigger locks and assertions are
unchanged. No shared remote/project database is used. General shard PGlite bridges are
separate in-memory processes; no database/test state, temporary encryption material,
credentials, `.env`, node_modules or pytest output is cached between jobs.

The runner refuses a missing native DSN/disposable opt-in. Every shard must finish
without skips and with a passed call for every selected node. Per-shard JSON and JUnit
artifacts include the full inventory, selected IDs, exact checkout SHA and timings.
Artifacts are scoped to run attempt and expire after 14 days.

Collection identities use source-pinned module/function plus every pytest parameter
index (PYTEST_PARAMETER_INDICES_V1). One accepted security test constructs a random
UUID endpoint at collection time: its human-readable node label differs across
processes. The first optimization run correctly failed the aggregate rather than
silently accepting different inventories. Report schema 2 compares parameter indices,
retains original runtime node labels separately and never changes pytest item.nodeid,
test inputs/assertions or execution order. All distinct parameter cases remain unique;
source SHA and exhaustive collection stay mandatory. Older display-label report schema
is rejected. Unit tests exercise a real synthetic pytest collection with random labels.

`backend-quality` retains every existing Ruff/GHCR tooling check and adds CI tool tests.
`backend-smoke` retains the 19 offline TLS/socket checks plus all five existing research /
evaluation smoke commands. Nothing is replaced with mocks or reduced sample sizes.

## Merge gate and cancellations

The original `backend` job/check name stays unchanged. It runs with `always()` and
requires backend-tests, backend-quality and backend-smoke to be successful. Failed,
skipped, cancelled or absent dependencies fail the gate. The aggregate verifier checks
all five unique shard reports, matching checkout/inventory fingerprints, no skips or
JUnit failures, exact once-only union and dedicated exhaustive native coverage.

All previous checks (Flutter, database/RLS, image, assets, deployment-script fixtures,
private GHCR access) retain their names/behavior. backend-image still needs backend;
Publish still requires successful same-repository main Checks. This task does not
change repository branch-protection settings (none were configured at audit time).
It preserves workflow gates; enabling branch protection is a separate owner action.

Checks concurrency is keyed by workflow + PR number/ref and cancels obsolete Checks
runs only. It cannot cancel Publish/CD because their groups/workflows are separate.
No actions:write token, SSH credential or deployment authority is introduced.

The shared composite setup uses setup-python's pip download cache keyed by Python,
requirements-ai.lock and pyproject.toml plus the existing setup-node/npm lockfile cache.
Install commands retain the same lock constraints and npm --ignore-scripts. Warm cache
misses still install from the existing dependency specification.

## Local tool validation and benchmark commands

From repository root (use the project Python environment):

```sh
python -m unittest discover -s .github/scripts/tests -v
python .github/scripts/backend_ci.py plan
# From backend/, against an isolated checkout without .env:
python ../.github/scripts/backend_ci.py run --shard 1 --output ../tmp/backend-ci/1
# Shard 0 additionally requires a disposable local PostgreSQL service, never Cloud.
```

After doing useful local validation, take a bounded status observation rather than
watching/polling CI continuously. Once the optimized Checks run completes:

```sh
gh run view RUN_ID --json databaseId,url,headSha,status,conclusion,createdAt,updatedAt,jobs > tmp/optimized-run.json
python .github/scripts/backend_ci.py benchmark --run tmp/optimized-run.json --output tmp/backend-benchmark.json
gh run download RUN_ID --pattern 'backend-shard-*' --dir tmp/backend-evidence
python .github/scripts/backend_ci.py verify --directory tmp/backend-evidence --sha CHECKOUT_SHA
```

CHECKOUT_SHA is the GITHUB_SHA in shard evidence (a PR merge ref can differ from the
PR head). Benchmark HEAD is the workflow run's reported headSha. Do not report a
pending run, a local estimate or native Windows SKIP as successful CI coverage.
If runner queue contention prevents the target, retain and report that observation;
never drop coverage/assertions or weaken merge checks to manufacture a speedup.

Rollback is reverting this CI-only PR; no schema/runtime rollback is involved.
Historical Phase 4-9A artifacts and A2 handoff ZIPs remain unchanged.

References: [GitHub concurrency](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency),
[conditional job semantics](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions),
[setup-python v5 cache](https://github.com/actions/setup-python/blob/v5/docs/advanced-usage.md#caching-packages).

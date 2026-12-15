> Historical preparation handoff from PR #21. Its unavailable-gate findings were the
> input to [A6.1](ai-verification-activation.md); operational live tests are still NOT_RUN.

# A6 preparation handoff

Review boundary: preparation only; no live budget has been authorized. Branch
`feat/ai-provider-acceptance`; exact HEAD and CI evidence are recorded in its Draft PR.
PR #20 was merged at `40f56cdc16d2b2561e480da8a373fa83b1804d0f` with the exact approved
head guard, successful A5 CI and no CD enablement. Local main was fast-forwarded.

## Delivered

- [Live matrix/runbook](provider-live-acceptance.md): exact existing probe kinds,
  schemas, fixed synthetic input, one-call reservations, independent Embedding decision,
  owner approval and monetary ceiling prerequisites, signed policy/bootstrap sequence,
  encrypted key custody, recovery, sanitized reporting and activation blockers.
- Offline CLI `scripts/prepare_provider_acceptance.py`: no .env/key/DB/network access,
  no execution switch; proposed schema hashes from production implementations; explicit
  text registry identity required for an optional independent Embedding proposal.
  Immutable output directories, exact-byte manifest; repeated reports are reproducible.
- Session-bound Admin job cancellation: account, session (including same-account new
  session), permission and repository rechecked after the asynchronous confirmation.
  Valid confirmation still sends exactly one idempotent cancel request.
- Regression asserting a legitimate Admin using real API/service/disposable SQL cannot
  verify/promote a DRAFT today; no successful LIVE_COMPATIBILITY row is manufactured.

## Not delivered / blockers

| Requirement | Status and reason |
|---|---|
| Generation live compatibility | NOT_RUN: exact Xingchi/gpt-6-luna credential/auth/backend permission, data-use and spending approval missing |
| Embedding live compatibility | NOT_RUN: independent provider/space/model/dimensions and credential not selected/approved |
| Operator registration/key setup | Runbook only; no operational policy, permit, credential or signing/KEK material provisioned |
| Controlled verification | BLOCKED: existing verify endpoint unconditionally 503; no complete guarded promotion command |
| Positive managed ai-v2 through legitimate activation | BLOCKED/NOT_RUN: service and SQL guard both refuse ACTIVE ai-v2; not replaced by pure graph or seeded historical fixture tests |
| Semantic quality | NOT_RUN: separate expert/quality evaluation, not schema/probe success |
| Production / Cloud / R2 / VPS / CD | Not authorized; no changes made |

No new activation contract or executable migration is added. Before positive A6
acceptance, review and implement evidence-consuming verification/activation gates with
local migration/RLS/native tests; preserve no-synthetic-operational-promotion invariants.
Then obtain the exact live approval described in the runbook. Do not lift existing gates
because a key is present or a preparation report was generated. No owner needs to send
credentials through chat/Git; the approval names the private credential reference only.

## Offline reproduction

From repository root, with the existing locked environment:

```powershell
backend/.venv/Scripts/python.exe scripts/prepare_provider_acceptance.py --output tmp/a6-new-evidence
Set-Location backend
.venv/Scripts/python.exe -m pytest tests/unit/test_provider_acceptance_preparation.py tests/integration/test_provider_configuration.py tests/integration/test_provider_review.py tests/integration/test_provider_runtime.py tests/integration/test_rag_indexes.py tests/security/test_provider_configuration_api.py -q
.venv/Scripts/python.exe -m ruff check . ../scripts/prepare_provider_acceptance.py
.venv/Scripts/python.exe -m ruff format --check . ../scripts/prepare_provider_acceptance.py
```

Full backend and database/RLS tests retain existing disposable fixtures. Real PostgreSQL
role/concurrency and isolated Linux DNS/TLS socket assertions remain in optimized CI;
PGlite success is not native PostgreSQL evidence. No schema/engine/research changes need
re-running full historical Rasch/Bayes/GACAT studies; existing regression/smoke CI remains.

```powershell
. E:/DATN/xcross/portable-env.ps1
Set-Location admin_web
flutter analyze
flutter test --reporter expanded
```

Actual PASS/FAIL/SKIP, source scope, immutable report hashes and CI status belong in
the Draft PR at its exact HEAD. Preserve `.vscode/` and stop for review; do not merge
this PR or infer authorization for live/provider/Cloud actions from offline PASS.

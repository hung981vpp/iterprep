# Phase 9B.2 — Learner competency profile

## Scope and trust boundary

The existing `/competency` placeholder now reads authenticated backend contracts.
No assessment/diagnosis algorithm, publication gate, schema, threshold, provider,
worker or infrastructure configuration changes. A6.2 live acceptance remains pending
and is independent of this screen. No live provider call is used in its tests.

The app uses the current career goal and exact published framework ID/version.
It renders backend MET/BELOW/INSUFFICIENT labels, stored targets, evidence counts,
theta estimates and posterior SD. It does not classify ability, subtract theta
from a target, invent a percentage, calculate a confidence interval or update a
posterior. Formatting to two decimal places is presentation only.

## Existing read contracts

All paths below use the shared bearer-authenticated `ApiClient` under `/v1`.
No Supabase table reads or provider calls occur in the client.

| Read | Purpose |
| --- | --- |
| `GET /goals` | Existing career adapter refreshes the authenticated current goal. |
| `GET /goals/{id}/skill-summary` | Authoritative current usable published summary; unavailable responses contribute no numerical data. |
| `GET /goals/{id}/assessments?limit=1` | Only when summary is unavailable; distinguishes no assessment history from insufficient usable evidence. Does not pick the newest result using UUID order. |
| `GET /catalog/frameworks/{id}` | Exact framework/version skill names and published targets. |
| `GET /assessments/{id}/result` | Corroborates summary assessment ownership, completion, calibrated publication, skill IDs, statuses, counts and numerical fields using the existing safe parser. |

A second summary read checks that assessment identity and evidence fields did not
change while the independent reads were assembled. Any observed disagreement,
withdrawal, framework mismatch or outdated goal yields a stale state with no
numerical cards. Duplicate/malformed skills fail closed. Missing SD is labeled
unavailable rather than invented; INSUFFICIENT never displays a prior as measured.

These independent GETs are observations, **not an atomic database snapshot or a
continuous revocation subscription**. A withdrawal after the final read can only
be detected on a subsequent refresh. Manual reload rechecks the current goal and
all profile reads; the client does not use saved numerical fallback data on errors.
The server remains the publication authority. Historical result DTOs alone are
insufficient because current summary usability can be withdrawn independently.

## Feature boundaries

- `domain`: immutable profile display records and repository interface.
- `data`: read-only composition, scope/publication checks and numeric validation.
- Riverpod providers: repository is scoped to the authenticated API client; profile
  depends on the current goal and is auto-disposed. Obsolete account/goal responses
  cannot populate the next scope. Failed refresh hides previous values.
- `presentation`: Vietnamese loading, empty, insufficient, stale, permission/error
  and published states; no direct HTTP or scoring.

The screen reuses AppPage/PaperCard/ActionButton, Cupertino theme tokens and Be
Vietnam Pro. It inherits the application Liquid Glass wrapper; it introduces no
new glass renderer or font. Narrow phones, landscape, desktop width and enlarged
text are covered. Light/dark screenshot fixtures are explicitly synthetic.

## Navigation and gaps

A completed assessment has an explicit `Xem hồ sơ năng lực` action with exact
`goal` and `assessment` query pins. Old-goal or superseded-result links cannot
silently display a different result. The learner may explicitly open the current
goal profile. Existing terminal `Về phiên hiện tại` behavior remains intact;
no route automatically starts an assessment.

`Kỹ năng cần củng cố` lists only backend BELOW statuses. No learner-safe
misconception read contract exists in the current API; internal diagnosis
snapshots/likelihoods are not exposed or interpreted by this phase.

`Đến không gian học` passes goal/assessment references to the existing Learning
route. It creates no AI job or learning plan. Phase 9B.3 must recheck current
readiness/evidence before generation; query parameters are navigation context,
not authorization or a replacement for server validation.

## Verification and evidence

Commands from `mobile/`, after loading `E:/DATN/xcross/portable-env.ps1` on Windows:

```text
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter test --no-pub test/features/competency
```

The client contract fixture lives only in `mobile/test/fixtures/competency_contract.json`.
Backend unit validation checks real Framework/Goal/Session schemas against that
fixture. Role-bound integration regressions check summary publication, withdrawal,
IDOR/locked accounts and read-only behavior in a disposable PGlite database.
These local integration tests do not claim native multi-connection concurrency.
The unchanged full CI runs existing PostgreSQL/RLS/native regression jobs.

The widget suite writes `tmp/9b2-screenshots/competency-light.png` and
`competency-dark.png`; these are ignored synthetic renders, not production or
physical-device evidence. Test logs live under ignored `tmp/9b2-*.log`.
No Android/iOS physical-device or live backend acceptance is claimed.

PR #24 was merged first at `68c74136244b80286f2d10e885d034e76f64c607`.
PR #23 then merged at `c17f454026b6af79357542d29a9fd59b0548fc43` after
its documentation-only merge candidate `64ef358627ae0053588a7aab67ec960a92bcecc9`
passed full CI. Both main Checks runs passed. The two implementations were retained.

Local validation at the 9B.2 handoff:

| Check | Actual result |
| --- | --- |
| Full Mobile suite | 156 PASS / 0 FAIL / 0 SKIP (baseline 99; 57 new cases) |
| Focused competency suite | 57 PASS / 0 FAIL / 0 SKIP |
| Flutter analyze | No issues |
| Dart format check | PASS |
| Relevant backend/unit/security/learning integration suite | 31 PASS / 0 FAIL / 0 SKIP |
| Ruff check / format check, backend | PASS; 186 Python files formatted |
| Native PostgreSQL locally / physical devices / live providers | NOT_RUN; native regression remains in full CI |

The local backend run emitted one pytest cache-write permission warning; assertions
completed successfully. CI status is reported on the Draft PR, separately from
these local results. No historical research study was rerun or modified.

Final presentation-review regression: the all-skills-met message requires a
nonempty list containing only MET. Any INSUFFICIENT skill gets an explicit
insufficient-evidence notice, including mixed BELOW/INSUFFICIENT results.
Widget regressions cover all-MET, all-INSUFFICIENT, MET/INSUFFICIENT,
BELOW/INSUFFICIENT and an empty list. This is a display condition only; backend
publication/measurement rules are unchanged.

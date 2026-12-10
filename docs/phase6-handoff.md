# Phase 6 handoff — Bayesian Knowledge Diagnosis

Baseline handoff 64c2e2e; các sửa tích hợp và evidence mới xem
[Phase 6 final review](phase6-final-review.md).

## Git và phạm vi nghiệm thu

PR #3 HEAD được user nghiệm thu: 5b053aed715589678d53ac8c8f3d23481169beb0.
Kiểm tra exact HEAD, completed CI, CLEAN/MERGEABLE, review state (không formal GitHub
review, user đã nghiệm thu), workflow chỉ Checks, deployments rỗng. Merge commit
7f37752f162246b395dfdbe8b8742e2f7a542d58, main local fast-forward, tree bằng accepted tree.
Không force push/rewrite/delete branches hoặc overwrite user files.

Branch feat/knowledge-diagnosis từ main mới; [PR #4](https://github.com/hung981vpp/iterprep/pull/4)
base main. Không merge PR #4. Source commits riêng:

- 321ecc1 — feat(diagnosis): implement immutable binary Bayes engine.
- 67582ba — feat(assessment): integrate pinned knowledge diagnosis atomically.
- 65c48b845cef4a4b6afda21654563290ceb957bf — feat(research): add reproducible Bayesian diagnosis simulation.

HEAD documentation cuối xem PR/commit, không ghi SHA tự tham chiếu trong file này.

## Quyết định phương pháp và kiến trúc

[Mô hình toán học/sequence/golden](bayesian-knowledge-diagnosis.md) và
[Assessment integration](assessment-service.md) mô tả đầy đủ.

Separate binary hypotheses theo skill/scope, có thể đồng thời tồn tại; không dùng
categorical normalization giữa hypotheses. Unknown/outside-model không được định lượng
bằng 1-sum(marginals). Prior/likelihood mọi option, kể cả correct, cần declared provenance/
validation/evidence. Không suy model từ tag Muse, IRT theta hoặc tần suất JD. Likelihood
not H có ý nghĩa marginal trong local scope, không phải joint co-occurrence model.

Log-space immutable update, explicit zero support/zero-predictive error, per-H family
dedup và observation receipt ledger; restore replay kiểm chứng counts/outcomes/posterior
và fingerprint. Max binary entropy gain đúng System Design, không mutation hoặc GACAT.
Model policy không có default production threshold; absence không đủ kết luận.

Optional server bundle tận dụng immutable config settings, snapshot và diagnosis_state/
diagnosis_snapshot JSON hiện có; không migration/schema/dependency production mới. Giữ
Rasch/boundary state và legacy Phase 5 session, primary skill only. Exact backend option ID,
không index sau shuffle. Failure activated model/state rollback answer/Rasch/Bayes/
next exposure/receipt/audit; missing model by design explicit reason và Rasch vẫn hợp lệ.
Không learner projection cho likelihood/posterior/tags/trace hoặc Learning Plan.

## File thêm mới

- backend/app/diagnosis/engine.py — schema/models/provenance, Bayes, state/restore, entropy/gain/status.
- backend/app/diagnosis/runtime.py — server bundle, pin/legacy compatibility, catalog and state adapters.
- backend/tests/integration/diagnosis_fixture.py — isolated SYNTHETIC bundle/config factory.
- backend/tests/integration/test_diagnosis_assessment.py — transaction/legacy/policy/secrecy regressions.
- backend/tests/unit/test_diagnosis_engine.py — Fraction golden, validation/log-space/family/state tests.
- backend/tests/unit/test_diagnosis_simulation.py — exact-byte hash/repeatability/abstention tests.
- research/simulation/diagnosis_synthetic.py — explicit synthetic model factory, not production default.
- research/simulation/diagnosis_simulation.py — labelled generating/inference models and reproducibility manifest.
- docs/bayesian-knowledge-diagnosis.md và tài liệu này.

## File thay đổi

- backend/app/assessment/service.py — optional diagnosis validation/init/restore/update/results.
- backend/app/assessment/repository.py — scoped catalog SELECT, internal result/audit outcomes; safe DTO unchanged.
- backend/tests/integration/pg_support.py — recursive UUID/date/JSON parameter adapter for disposable PGlite.
- backend/tests/integration/test_assessment_native.py — thêm 11 native cases, giữ toàn bộ assertions Phase 5.
- .github/workflows/checks.yml — thêm labelled simulation smoke; PostgreSQL native service và privileges giữ nguyên.
- docs/assessment-service.md, docs/assessment-api.md, docs/implementation-status.md, research/README.md.

Không sửa Rasch/EAP, RoundRobinUUID, 72 Muse hoặc Flutter client source. Không thêm dependency.

## Test thực tế

| Phạm vi | Kết quả |
| --- | --- |
| Accepted Phase 5 baseline | 362 backend PASS; 47 DB PASS; 18 native PASS |
| Phase 6 local full | **417 PASS / 0 FAIL / 29 native SKIP**, 168.90s |
| Numerical/golden/simulation group | **53 PASS** |
| Diagnosis integration group | **20 cases** trong full suite PASS |
| [Source CI 65c48b8](https://github.com/hung981vpp/iterprep/actions/runs/48510008160) | **446 PASS / 0 FAIL / 0 SKIP**, 205.59s; **29 native PASS** |
| Database invariants/RLS local và CI | **47 PASS / 0 FAIL / 0 SKIP** |
| Ruff check + format check | PASS, 87 files trong scope CI |
| Flutter Mobile/Admin jobs | PASS; client source unchanged |

Local skip vì không có native PostgreSQL loopback; không coi PGlite là concurrency proof.
CI sử dụng PostgreSQL 17 ephemeral, restricted API logins/RLS, production transaction code.
11 native diagnosis cases mới gồm same/different key/body race, controlled rollback sau
receipt/audit writes với waiter PID, GET snapshot trong answer/completion/cancellation và
question/parameter withdrawal cả hai commit orders. Original 18 native cases vẫn chạy.
Không làm yếu assertions Phase 4/5. CI simulation smoke cũng PASS. Supabase Preview SKIPPED,
không deployment. Một Starlette/httpx deprecation warning cũ, không suppress nó.

Full run local đầu phát hiện adapter PGlite thiếu recursive UUID array conversion;
đã sửa và rerun full PASS, không đổi native query param types hoặc production validation.
Local dùng -p no:cacheprovider vì pytest cache ACL/path lỗi đã có, không bỏ test.

## Golden và simulation evidence

Independent fractions: p=1/5, a=(2/5,3/5), c=(9/10,1/10); B,B,A cho posterior .6,.9,.8,
max abs error 2.220446049250313e-16, tolerance 1e-12. Independent Shannon gain reference
.1525415011250036 bits; actual .15254150112500364, error 5.551115123125783e-17.
Long-chain 1.000 observations giữ log evidence khi displayed p underflow và phục hồi .5.

Hai output local mới, giữ lịch sử run-a, không overwrite:

```text
output/research/phase6-diagnosis/final-a/manifest.json
output/research/phase6-diagnosis/final-b/manifest.json
output/research/phase6-diagnosis/reproducibility-final.json
output/research/phase6-diagnosis/golden-verification.json
```

Seed 247, 300 simulated learners, 8 families/items, three scenarios cùng generated truth/
responses. Deterministic SHA-256 cả hai readback:
5be782a929661ba0005dab15b1c6056a7812ec06e9c9edd7f9093d5ba3a71966.
Runtimes 2.09947s/2.33121s phụ thuộc môi trường, excluded deterministic bytes. Manifest có
source hashes/commit/library versions; outputs label SYNTHETIC/SIMULATION, không DB/participant data.

Specified-model Brier .022985, coverage .946667, conditional precision/recall/F1
1/.945455/.971963. Prior misspecification Brier .041868, coverage .87; likelihood
misspecification Brier .086849, coverage .913333, conditional recall .428571. Đọc bảng
đầy đủ và full-population detection rate tại tài liệu engine; không bỏ abstention khi
so classification metrics. Đây không phải empirical validation/calibration hoặc bằng chứng GACAT.

## Chạy lại và giới hạn

Từ backend/:

```powershell
.venv/Scripts/python.exe -m pytest -p no:cacheprovider
.venv/Scripts/python.exe -m ruff check . ../research/simulation ../research/tools ../scripts/import_questions.py
.venv/Scripts/python.exe -m ruff format --check . ../research/simulation ../research/tools ../scripts/import_questions.py
```

Database: npm test trong supabase/checks/. Native chỉ trên DB loopback trống disposable
riêng với ITERPREP_NATIVE_TEST_DSN + ITERPREP_NATIVE_DISPOSABLE=1, không Cloud hoặc DB
có dữ liệu cần giữ. Repeat simulation vào output directory mới như hướng dẫn kỹ thuật.

Chưa model/taxonomy/prior/likelihood/policy production thẩm định, empirical evaluation,
learner diagnosis projection, authoring UI, joint diagnostic model, Learning Plan hoặc
load benchmark. JSON state/ledger/pinned model tăng theo evidence/mapping size, có resource
guard nhưng chưa throughput production. Model retirement/incident workflow riêng chưa có;
pin version nghĩa không silently hot-swap hoặc recompute kết quả lịch sử.

Không Cloud/VPS apply/deploy/import, không publish framework/config/calibration/approval thật,
không private bank/answer/raw ZIP/credentials/participant data lên GitHub. Muse source hash
và accepted psychometrics/selection bytes giữ nguyên. .vscode/ untracked của user giữ nguyên.
Dừng PR #4 cho ChatGPT review, không tự merge hoặc bắt đầu Phase 7/GACAT/AI/RAG/Pilot.

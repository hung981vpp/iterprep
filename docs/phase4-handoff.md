# Phase 4: bàn giao Rasch 1PL / Grid EAP

## Kết quả và quyết định

- Engine thuần tại assessment/psychometrics.py, dùng NumPy 2.5.5 / SciPy 1.18.1 exact.
  Không DB/API/AI, không schema mới cho engine; chưa nối Assessment Service.
- Stable sigmoid/Fisher và posterior log-space, EAP/variance/SD/Expected Information.
  Frozen state/config theo kỹ năng; serialization có schema/config fingerprint.
- UNMEASURED trả None khi chưa có response; không MET/BELOW hay target_theta.
- Manifest schema_version độc lập package_version, legacy adapter, dynamic counts,
  coverage riêng, operational projection và fingerprint denylist cho nguồn bị loại.
  Muse 72 câu giữ nguyên, không thêm câu hoặc suy content history 13 item thiếu.
- Mô phỏng chỉ có số học SYNTHETIC/SIMULATION, không dùng b từ Muse/JD/EASY-HARD.

[Thiết kế, public API, golden và sensitivity](psychometric-engine.md).
[Manifest importer](question-bank-api.md). [Trạng thái](implementation-status.md).

## Kiểm thử thực tế

| Bộ kiểm tra | Trước | Sau | FAIL / SKIP |
| --- | ---: | ---: | --- |
| Backend full | 167 | 253 | 0 / 0 |
| Database/PGlite/pgvector | 45 | 45 | 0 / 0 |
| Admin widget | 24 | 24 | 0 / 0 |
| Mobile widget | Chạy lại vì format fixture | 66 | 0 / 0 |

Backend gồm 17 manifest regression mới và 69 numeric/golden/research test. Ruff check
và format check được chạy từ cwd backend giống CI; analyzer hai client sạch. Còn một
cảnh báo Starlette/httpx deprecation trong bộ test. Không build/reinstall thiết bị.

Tám golden dùng quad độc lập, max sai số mean/variance/SD/EFI ~2.5251e-6, abs tolerance
5e-6 cho tám case đó. Chuỗi 3,000 toàn đúng/toàn sai, rare-event b=1e300, permutation,
restore mismatch, failed update immutability và skill isolation đã qua. Test stress
không che giới hạn grid: sai số cắt miền [-5,5] ~0.95443 ở case 100 correct b=3;
không áp dung sai golden một cách sai lệch cho mọi posterior.

Actual Muse kiểm tra lại qua manifest legacy/modern: nguồn và namespace/release/hash
khớp; file dry-run không mở DB; preview/audit-error rollback, commit local tạm 72 và
replay 72/72 không trùng. Source payload/projection khớp JSON, metadata đúng 59/13.
Nguồn v0.2 thật bị từ chối sau đổi tên/version, reformat, đảo thứ tự và thêm metadata.
DB local disposable PGlite, không native TCP/psycopg login hoặc Supabase Cloud.

## Nghiên cứu thực tế

Hai run seed 247, 500 learner tổng hợp, hai kỹ năng, 24 item/kỹ năng: 24,000 responses
và 1,000 ước lượng. Theta Normal(mean=0,SD=1), b Normal(mean=0,SD=1.2).
RMSE 0.4684358282; MAE 0.3683182389; Bias -0.0236196060.
Thời gian 27.7939s / 26.7169s; kết quả deterministic bằng byte và SHA:
`118a775a2d8bd7507721608a0ecf329a5f8704815f40e591772499513aac8762`.
Manifest có config/RNG/library/engine/commit/source hashes; runtime tách riêng.
Sensitivity gồm 9 case × 5 cấu hình = 45 so sánh, không tuyên bố grid tối ưu.
Đây không phải calibration, nghiên cứu trên sinh viên hoặc so sánh GACAT.

## Git review

- PR phụ thuộc: [#1 Question Bank/Importer](https://github.com/hung981vpp/iterprep/pull/1).
- Commit Question Bank/Importer: `04105ee`; bản sửa CI trên cùng PR: `1627533`.
- Branch giai đoạn này: `feat/rasch-eap-engine`, base `feat/question-bank-importer`.
- General manifest: `95ec642`; engine Rasch/EAP: `645fca9`; research/golden: `b55ec92`;
  các commit tiếp theo bổ sung projection, CI, stress và tài liệu.
- Có merge commit đồng bộ prerequisite vào feature branch, không merge main/rebase/force push.
- AGENTS.md đã có workflow Git cho các nhiệm vụ tiếp theo. URL PR engine, final HEAD và
  CI status được kiểm tra trực tiếp và cung cấp trong bàn giao; không đoán SHA của commit tự chứa tài liệu.

CI đầu PR #1 phát hiện import classification phụ thuộc cwd và một Dart fixture chưa
format. Đã sửa first-party config/pin Ruff, format fixture, giữ nguyên assertion;
đồng bộ vào engine branch. Source review chỉ bao gồm code/docs/safe numeric fixtures,
không bank/answer keys, ZIP, raw JD, credentials, participant hoặc cache/build/output.
`.vscode/settings.json` của người dùng không được stage.

## File thêm mới so với prerequisite

- `backend/app/assessment/psychometrics.py`
- `backend/app/questions/import_manifest.py`
- `backend/tests/fixtures/rasch_eap_golden.json`
- `backend/tests/integration/test_import_manifest.py`
- `backend/tests/unit/test_psychometric_research.py`
- `backend/tests/unit/test_psychometrics.py`
- `docs/phase4-handoff.md`
- `docs/psychometric-engine.md`
- `research/simulation/__init__.py`
- `research/simulation/grid_sensitivity.py`
- `research/simulation/quadrature_reference.py`
- `research/simulation/rasch_simulation.py`

## File thay đổi so với prerequisite

- `.github/workflows/checks.yml`
- `README.md`
- `backend/app/questions/importer.py`
- `backend/pyproject.toml`
- `backend/tests/security/test_import_local_boundary.py`
- `docs/architecture.md`
- `docs/dependencies.md`
- `docs/implementation-status.md`
- `docs/question-bank-api.md`
- `research/README.md`
- `scripts/import_questions.py`

## Chưa triển khai và bước tiếp theo

Không official Assessment Session/Pilot API, mobile assessment, real calibration,
Bayesian Knowledge Diagnosis/GACAT, Agent/RAG/Learning/reassessment. Không áp migration
Cloud, import production, triển khai VPS, tạo expert approval hoặc công bố framework.
Không có quyết định nghiệp vụ mới cần xác nhận; default grid/prior vẫn là development
configuration. Cần review engine/validation và giới hạn truncation trước khi thiết kế
Assessment Service (nguồn/thang tham số, quyền, idempotency, transaction, eligibility).
Dừng ở bàn giao để ChatGPT review; chưa chuyển giai đoạn tiếp theo.

## Final review follow-up

Xem [bản sửa cuối](phase4-final-review.md) cho đính chính hash Windows, contract replay,
hai run mới và 265 backend tests. Bằng chứng Phase 4 cũ giữ nguyên, không ghi đè.
PR #2 tiếp tục chờ review/cho phép merge; chưa bắt đầu Assessment Service.

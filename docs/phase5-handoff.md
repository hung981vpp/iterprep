# Phase 5 — Assessment Service handoff

Bản bàn giao baseline 6651bd0. Các sửa sau final review và bằng chứng mới xem
[Phase 5 final review](phase5-final-review.md).

## Git và thứ tự hợp nhất

| Giai đoạn | Approved HEAD | Merge commit vào main |
| --- | --- | --- |
| PR #1 Question Bank/Importer | 1627533526276670a769719a96ae232da00c38db | 0f158f121e022f6c11b5c7e0d8fc1599cbfd241f |
| PR #2 Rasch/EAP | e4ae20b346bf8111dabb568730aac35878087264 | ba4787fff09a42c1285e143cc36e2cc16e05bc76 |

Đã kiểm tra HEAD/CI/mergeability/review/workflow trước merge. User đã nghiệm thu;
GitHub không có formal review. Workflow chỉ Checks, deployments rỗng tại preflight.
Merge PR #1 trước; PR #2 chuyển base main, diff trước/sau giữ nguyên và merge tree
khớp accepted HEAD. [CI mới sau retarget](https://github.com/hung981vpp/iterprep/actions/runs/48489953730)
thành công trước merge PR #2. Không force push, rewrite hoặc xóa branch.

Nhánh feat/assessment-service được tạo từ main mới. [PR #3](https://github.com/hung981vpp/iterprep/pull/3)
base main; không tự merge. Commit implementation 51990b27d8ecbd469392dfdebad3cc37cf311fdf;
publication/restore/concurrency fix e2820bfa35d1fdbc4b2de8a3e6591972d3eeef0a.
HEAD documentation cuối xem PR/commit Git; không tự nhúng SHA của chính file này.

## Kiến trúc và hành vi

[Service](assessment-service.md) có state diagram và sequence diagram Mermaid,
quyết định snapshot/eligibility/locks/receipt/selection/stop/boundary và rollback.
[API](assessment-api.md) liệt kê 11 endpoint, safe DTO, idempotency và lỗi nghiệp vụ.

Engine Phase 4 giữ nguyên. Chỉ INITIAL; config pin toàn phiên; baseline deterministic,
không GACAT. Dedicated tn_assessment_api không bypass RLS. Migration không thêm
bảng/cột hoặc quyền client; exposure-owner advisory lock bảo vệ issuance giữa modules.
Không dependency production mới. HTTP chỉ nhận goal/item/option và key, chấm phía
server. Thời hạn dùng clock DB sau khóa. Session hết hạn đóng idempotent, không phải
answer đã chấm; các lỗi input/engine/diagnostics/audit rollback toàn bộ.

Công bố MET/BELOW cần OPERATIONAL policy được chấp nhận, mode/kind CALIBRATED,
coverage/count/SD đủ, không sticky boundary warning và evidence chưa bị rút.
TEST/EXPLORATORY/PROVISIONAL không công bố; prior không được trình bày như năng lực.
Không tự tạo config/threshold/b production để làm Cloud ready.

## File thêm mới

- `backend/app/assessment/boundary.py`
- `backend/app/assessment/configuration.py`
- `backend/app/assessment/repository.py`
- `backend/app/assessment/router.py`
- `backend/app/assessment/schemas.py`
- `backend/app/assessment/selection.py`
- `backend/app/assessment/service.py`
- `backend/tests/integration/assessment_fixture.py`
- `backend/tests/integration/test_assessment_guards.py`
- `backend/tests/integration/test_assessment_native.py`
- `backend/tests/integration/test_assessment_service.py`
- `backend/tests/security/test_assessment_contract.py`
- `backend/tests/unit/test_assessment_domain.py`
- `supabase/migrations/20261210064940_assessment_service_access.sql`
- `docs/assessment-service.md`
- `docs/assessment-api.md`
- `docs/phase5-handoff.md`

## File thay đổi

- `.github/workflows/checks.yml`
- `README.md`
- `backend/.env.example`
- `backend/app/api/v1/router.py`
- `backend/app/core/database.py`
- `backend/app/core/settings.py`
- `backend/app/main.py`
- `backend/tests/integration/pg_support.py`
- `backend/tests/unit/test_health.py`
- `docs/architecture.md`
- `docs/database.md`
- `docs/dependencies.md`
- `docs/implementation-status.md`

Không sửa `assessment/psychometrics.py`, Muse JSON hoặc client source.

## Kiểm thử thực tế

| Phạm vi | Kết quả đã quan sát |
| --- | --- |
| Baseline Phase 4 | 265 backend PASS |
| Backend local cuối | 312 PASS / 0 FAIL / 4 native SKIP, 65.09s |
| Database invariants/RLS local PGlite + pgvector | 45 PASS / 0 FAIL / 0 SKIP |
| Ruff check và format check | PASS; kiểm tra cả research/simulation, research/tools, import script |
| CI implementation 51990b2 | 314 backend PASS / 0 FAIL / 0 SKIP; cả hai Flutter jobs và database PASS |
| [CI source cuối e2820bf](https://github.com/hung981vpp/iterprep/actions/runs/48494791302) | **316 PASS / 0 FAIL / 0 SKIP**, 95.39s; bốn native tests PASS |

Local còn một Starlette/httpx deprecation warning. Local không có native PostgreSQL;
không coi PGlite là bằng chứng concurrency. CI PostgreSQL 17 ephemeral chạy qua login
restricted, hai connection đã mở đồng thời với backend PID khác nhau. Ba case đã
PASS ở 51990b2: cùng key/body replay một lần, khác key cùng item chỉ một update, owner
RLS/direct client access bị chặn. Bản cuối cùng key/khác body trả conflict cũng đã PASS. Database, Mobile, Admin Web
và GitGuardian đều PASS; Supabase Preview SKIPPED, không deployment.

Integration dùng fixture SYNTHETIC TEST ONLY, TEST policy và constructor injection;
không công bố policy thử nghiệm thành production hoặc sửa enum production. Kiểm tra
restore bằng instance service mới, sai snapshot/fingerprint, IDOR/khóa tài khoản,
expiry/pause/resume/cancel, revoked item, pool eligibility/coverage, rollback engine/
audit, boundary warning, API extra fields và không lộ key/trace. Chưa xác minh
positive official publication với threshold thẩm định vì không có dữ liệu đó.

## Chạy lại kiểm thử

Chạy từ `backend/` để dùng đúng cấu hình Ruff của backend như CI:

```powershell
.venv/Scripts/python.exe -m pytest
.venv/Scripts/python.exe -m ruff check . ../research/simulation ../research/tools ../scripts/import_questions.py
.venv/Scripts/python.exe -m ruff format --check . ../research/simulation ../research/tools ../scripts/import_questions.py
```

Chạy `npm test` từ `supabase/checks/`. Native tests chỉ bật với
ITERPREP_NATIVE_TEST_DSN trỏ loopback **disposable trống riêng** và
ITERPREP_NATIVE_DISPOSABLE=1. Fixture bootstrap roles/schema/migrations, không dùng
DB local đang chứa dữ liệu cần giữ và tuyệt đối không dùng Cloud DSN. Workflow
Checks đã tạo service PostgreSQL ephemeral phù hợp; không cần provision Cloud để test.

## Giới hạn, an toàn và bước review

Chưa provision login/password/TLS runtime, apply migration/config trên Supabase Cloud,
import bank, deployment VPS hoặc kiểm thử Auth managed end-to-end. Chưa load test,
chưa race test đầy đủ giữa practice và assessment thực sự; migration tạo chung lock,
không suy test answer concurrency thành toàn bộ cross-module proof.
72 Muse giữ nguyên hash, RESEARCH/UNREVIEWED/IRT null, không dùng làm parameter bank.
Không sửa hồ sơ learner thật, không calibration/approval/framework publication thật.
Ngân hàng/ZIP/private data/credentials/output không nằm trong các commit Phase 5.
`.vscode/` có sẵn vẫn untracked, được giữ nguyên.

Các policy/threshold/scale production cần chuyên gia chấp nhận riêng và ngân hàng
đủ điều kiện trước triển khai; không yêu cầu người dùng hợp thức hóa fixture.
Sau review PR #3 mới quyết định nhiệm vụ tiếp theo; chưa REASSESS, GACAT, Bayesian
Diagnosis, AI/RAG/Learning/Pilot hoặc mobile assessment UI. Không tự merge PR #3.

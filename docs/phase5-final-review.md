# Phase 5 final review handoff

Baseline đã nghiệm thu: 6651bd0e0652c308b93eeb0f96aebc514ef78df2 (316 backend, 45 DB,
4 native PASS). Bản sửa chức năng: fab2a7fa2aa02946ca6fa1aa77539781f8758e19.
Branch feat/assessment-service, [PR #3](https://github.com/hung981vpp/iterprep/pull/3),
chỉ cập nhật để review, không merge. Không rewrite history hoặc thay branch của user.

## Quyết định và bằng chứng

| Vấn đề | Hiện thực | Kiểm chứng |
| --- | --- | --- |
| Target scale | Exact framework/version/link_version/scale/evidence attestation trong frozen config; snapshot pin; DB config/result guards | Đúng/sai/missing/duplicate link, config version mới không đổi phiên cũ, rehashed snapshot mismatch bị chặn |
| Withdrawal race | Evidence shared fence trong assessment, exclusive trước pre-lock của QuestionRepository/importer, statement UPDATE/DELETE triggers | Cả hai commit orders với question và parameter; dừng tại scoring/result checkpoint, exact pg_blocking_pids; test real QuestionRepository.retire trước FOR UPDATE |
| Consistent GET | Production transaction REPEATABLE READ READ ONLY trước identity SELECT | Answer/completion/cancel commit giữa session row và states/present, GET bằng toàn bộ DTO trước commit; receipt replay vẫn immutable |
| Explicit EAP | Bảy required fields, strict types/extra forbid, engine/fingerprint/config row match | Bỏ từng field ở start/restore, invalid field/NaN/bool/unknown quadrature/scale mismatch, raw settings/policy copy/version mismatch |
| Publication gates | Nhánh hợp lệ ra MET/BELOW; blockers policy/kind/count/withdrawal/boundary giữ null theta và không publication | Isolated SYNTHETIC fixtures dùng normal service path, không production bypass hoặc threshold thật |

Link là attestation đã được chuyên gia duyệt, không phải chương trình tự kiểm chứng
calibration hoặc đổi scale. Framework publication chỉ freeze cấu trúc/targets; readiness
đo cần config có exact link. Không gán scale cho DRAFT hoặc lịch sử. Snapshot legacy thiếu
link/EAP bị từ chối restore. Những kết quả đã công bố vẫn immutable; withdrawal sau đó
không tự rewrite hoặc retroactively re-score. Incident/invalidation/reassessment chưa triển khai.

## Migration, compatibility, rollback

20261210073504_assessment_scale_and_withdrawal_guards.sql: ba invoker functions/bốn
triggers, không bảng/cột/enum/index/grant UPDATE mới. Dùng settings JSONB hiện có;
không backfill hoặc data mutation. Config legacy không có assessment_service còn
nguyên nhưng không trở thành valid measurement config. New MET/BELOW cần exact scale
link, kể cả writer đi trực tiếp tn_assessment. Existing result rows không bị cập nhật.

[Service docs](assessment-service.md) có thứ tự khóa và publication/withdrawal commit
points; [API docs](assessment-api.md) có hai business codes mới và consistent GET semantics.
Rollback cần stop/drain writers, drop bốn trigger mới rồi ba functions, không CASCADE,
không xóa fields trong frozen snapshots/configs/results. Không dùng code cũ để tiếp tục
công bố khi gỡ guards mà chưa review; không có rollback/deployment Cloud được thực hiện.

Global evidence fence bảo thủ: readers/assessments dùng shared; content mutations cần
exclusive. Có thể ảnh hưởng throughput content khi nhiều assessment, chưa benchmark.
Direct maintenance SQL phải lấy exclusive trước pre-lock; statement trigger không sửa
thứ tự khóa tùy ý của transaction bên ngoài API. Deadlock/timeout rollback, không bypass.

## File thay đổi so với HEAD được review

- backend/app/assessment/configuration.py, repository.py, service.py.
- backend/app/core/database.py: opt-in read-only repeatable transaction, mặc định writer giữ nguyên.
- backend/app/questions/repository.py, importer.py: lock order trước evidence pre-lock, không đổi nội dung/import contract.
- backend/tests/integration/assessment_fixture.py, pg_support.py, test_assessment_native.py.
- backend/tests/integration/test_assessment_final_review.py (mới).
- supabase/checks/full-schema.test.mjs: giữ assertions cũ, thêm explicit link vào fixture và hai invariant tests.
- supabase/migrations/20261210073504_assessment_scale_and_withdrawal_guards.sql (mới).
- docs/assessment-service.md, assessment-api.md, database.md, implementation-status.md, phase5-handoff.md (link tới bản mới) và tài liệu này (mới).

Không sửa psychometrics.py, Muse JSON, client source hoặc dependency production.

## Kết quả thực tế

| Phạm vi | Kết quả |
| --- | --- |
| Backend local full | **344 PASS, 0 FAIL, 18 SKIP**, 124.56s |
| Database invariants/RLS | **47 PASS, 0 FAIL, 0 SKIP** |
| Ruff check + format check | PASS, 79 files formatted trong scope CI |
| [Source CI fab2a7f](https://github.com/hung981vpp/iterprep/actions/runs/48499553236) | **362 PASS, 0 FAIL, 0 SKIP**, 142.79s; **18 native PASS** |

Local skip chỉ là 18 PostgreSQL native cases không có loopback server. PGlite không
chứng minh concurrency. Native test suite dùng production ModuleDatabase.transaction
với dedicated tn_assessment_api/tn_content_api trong PostgreSQL 17 disposable, event
checkpoints và observed blocking PIDs, không random schedule. Bootstrap test có LOGIN
chỉ trên DB ephemeral trust-auth, không mở quyền production hoặc bypass RLS.
Source CI có một Starlette/httpx warning cũ và ba cảnh báo native pool open mặc định.
Fixture đã khai báo open=True tường minh; CI trên HEAD cuối kiểm tra lại, không suppress
warning hoặc đổi assertion. Database và hai Flutter jobs trên source CI đều PASS;
Supabase Preview SKIPPED, không deployment. Local -p no:cacheprovider tránh cache ACL/path error;
không làm yếu test/assertion hoặc bỏ chức năng kiểm thử.

Chạy lại từ backend/:

```powershell
.venv/Scripts/python.exe -m pytest -p no:cacheprovider
.venv/Scripts/python.exe -m ruff check . ../research/simulation ../research/tools ../scripts/import_questions.py
.venv/Scripts/python.exe -m ruff format --check . ../research/simulation ../research/tools ../scripts/import_questions.py
```

Database: npm test từ supabase/checks/. Native: chỉ DB loopback trống disposable riêng,
ITERPREP_NATIVE_TEST_DSN và ITERPREP_NATIVE_DISPOSABLE=1; không dùng database local có
dữ liệu cần giữ hoặc Cloud. Checks workflow đã provision service ephemeral phù hợp.

## Giới hạn và an toàn

Chưa có production target-scale attestation/config/boundary policy/calibrated real bank
được chấp nhận. Positive test không cung cấp bằng chứng khoa học cho target hoặc threshold.
Không áp migration/import Cloud, deploy VPS, sửa 72 Muse hoặc tạo approval/IRT thật.
Public commits chỉ chứa code, SQL/docs và fixtures synthetic. Bank/private ZIP/credentials/
participant data/output không được commit; source Muse giữ nguyên hash.
Không merge PR #3, không triển khai Bayesian diagnosis, GACAT hoặc giai đoạn khác.
.vscode/ của user vẫn untracked và giữ nguyên.

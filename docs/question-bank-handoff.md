# Question Bank Research v0.3: bàn giao cục bộ

**Cập nhật:** ngân hàng ứng viên chính đã chuyển sang Muse v0.3.2; xem
[tiếp nhận mới](question-bank-muse-v032.md). Phần dữ liệu Codex v0.3 dưới đây là lịch sử.

## Kết quả và vị trí thay đổi

| Phạm vi | File/thư mục | Kết quả |
| --- | --- | --- |
| Backend | `backend/app/questions/{schemas,repository,router,importer}.py` | Ngân hàng, phiên bản, review, nguồn, audit, import |
| Ghép API | `backend/app/main.py`, `backend/app/api/v1/router.py` | Dùng Content pool và bearer/role hiện hành |
| Migration | `supabase/migrations/20261210032224_question_bank_authoring.sql` | Provenance external AI, revision, nguồn URL, guard/RLS |
| Admin | `admin_web/lib/features/questions/`, `features/reviews/presentation/reviews_routes.dart` | Danh sách, biên soạn, preview, lịch sử, queue/review |
| Import | `scripts/import_questions.py` | Mặc định kiểm tra file; DB preview rollback; apply riêng |
| Mapping | `research/mappings/competency-v0.3.json` | 21 kỹ năng sang taxonomy 42 kỹ năng, không seed |
| JD | `research/tools/analyze_jd_v03.py` | Thống kê mô tả, tránh cộng lặp REQUIRED/PREFERRED |
| Kiểm thử | `backend/tests/`, `supabase/checks/full-schema.test.mjs`, `admin_web/test/app/question_flows_test.dart` | Unit/integration/security/contract/invariant/widget/import |
| Riêng tư | `output/research/iterprep-research-v0.3/` (ignored) | JSON/CSV 72 câu, baseline, QA, manifest, biểu mẫu, báo cáo |

Danh sách file cụ thể và hash đi kèm source snapshot trong ZIP riêng tư. Snapshot là các
file thay đổi so với base commit, cần repository gốc; không phải một deployment độc lập.
`.vscode` của người dùng, cấu hình bí mật, build, cache và ngân hàng đáp án không nằm trong
source snapshot. Không stage, commit hoặc push trong giai đoạn này.

## Quyết định kỹ thuật

1. Dùng batch/version/hash để khai báo AI biên soạn bên ngoài. Không giả internal ai_run
   hoặc gắn EXPERT cho dữ liệu AI. External AI bắt buộc RESEARCH, bị chặn assessment chính thức.
2. Nội dung APPROVED bất biến; clone tạo bản nháp mới không copy review/IRT. Review phải
   do expert đang có quyền, đúng revision; admin không tự có quyền expert.
3. Cùng artifact import lặp không tạo thêm; nội dung không đổi giữa hai release được reuse.
   Toàn bộ batch/items/questions/sources/audit trong một transaction; lỗi rollback.
4. Mapping PARTIAL được ghi rõ, không chỉnh taxonomy hoặc framework từ dữ liệu nghiên cứu.
5. Pilot chỉ được thiết kế ở giai đoạn này, tách dữ liệu/thẩm quyền với kết quả chính thức.

## Hướng dẫn và bằng chứng

- [Hợp đồng API, tương thích migration, importer](question-bank-api.md).
- [Bảng mapping 21 kỹ năng và technology aliases](research-skill-mapping.md).
- [Thiết kế pilot/consent/response/hiệu chuẩn](pilot-study-design.md).
- [Trạng thái và kết quả kiểm thử thực tế](implementation-status.md).

149 test backend, 45 test SQL/PostgreSQL/PGlite, 24 test Admin đã qua; Ruff/analyzer sạch,
build Web release thành công. Có một cảnh báo deprecation ở bộ test Starlette/httpx.
Không dùng kết quả fixture hoặc build Web để khẳng định đã xác minh Cloud, thiết bị
vật lý hoặc luồng browser đăng nhập thật.

## Vấn đề chưa giải quyết

- Migration mới chưa triển khai; API ngân hàng mới cần migration trước khi dùng live.
  Không có quyền triển khai Cloud/import thật trong yêu cầu hiện tại.
- 72 câu cần expert độc lập kiểm duyệt; lưu ý wording/construct của ba câu gốc nằm
  trong QA riêng tư. Nhãn họ chưa chứng minh local independence.
- Chưa có người tham gia, consent, response, calibration hoặc ngưỡng năng lực được
  thẩm định. Không tạo trọng số/ngưỡng thay thế để công bố 20 framework DRAFT.
- Chưa có pilot collection API; chưa đo concurrency nhiều connection, retention/backup
  thực tế hoặc xác minh Questions/Reviews qua browser với bearer người dùng thật.
- Chưa triển khai AI Agent/GACAT; không có tham số IRT hoặc kết luận đạt/không đạt tự sinh.

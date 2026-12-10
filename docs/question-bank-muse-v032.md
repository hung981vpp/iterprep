# Tiếp nhận Question Bank Muse v0.3.2

## Ngân hàng ứng viên chính

Theo lựa chọn của người vận hành, Muse v0.3.2 thay thế gói Codex v0.3 trong vai trò
ngân hàng ứng viên chính. Gói Codex vẫn giữ ở output lịch sử riêng tư, không được ghép
24 câu mới của nó vào bộ Muse. Không xóa hoặc ghi đè các thay đổi mã nguồn đã làm.

`research/question-bank-selection.json` ghi package/hash và trạng thái lựa chọn, không
chứa câu hỏi hay đáp án. Package namespace là `iterprep-muse-backend-fresher`, độc lập
với `iterprep-backend-fresher` của gói trước. Trùng external ID hoặc family ID giữa hai
nhà biên soạn không được dùng làm bằng chứng rằng chúng có cùng lineage/nội dung.

Nguồn: `iterprep-question-bank-v0.3.2.zip` do người vận hành cung cấp. SHA-256 ZIP:
`2799c068be32bc68e83a83daee4a84c310e4a012eb1b3741fe2076b12d8dc78a`.
SHA-256 JSON chính:
`54e9cad586c7851e41856b125cf0760e12288aeac6adaf5d538bffac36226f81`.
72 câu / 48 họ / 6 kỹ năng; mọi câu UNREVIEWED / AI_AUTHORED_CANDIDATE / IRT null.
Lựa chọn này chưa phải expert approval, calibration hoặc điều kiện công bố framework.

## Metadata và provenance

Candidate importer chấp nhận các trường Muse: repo_skill_id, level, technology, topic,
code_snippet, difficulty_rationale, answer_verification_evidence, family_distinction,
content_version và revision_history. Trường lạ bị từ chối để tránh âm thầm bỏ dữ liệu.
repo_skill_id được đối chiếu mapping có sẵn; không tạo taxonomy mới. Nhãn technology
nguồn được giữ nguyên trong snapshot; projection vẫn thuộc track Backend Python hiện có,
không tự biến các nhãn PostgreSQL/HTTP/FastAPI thành công nghệ vận hành mới.

59 item có content_version="0.3.2" và revision_history dạng list chuỗi; 13 item không có
hai trường này. Không tự gán 0.3.2, tạo timestamp hoặc suy đoán version cũ cho 13 item.
Package version, source content_version, source revision_history, question version và
revision chỉnh sửa backend là các khái niệm riêng. Nhận xét QA trong dữ liệu gốc được
giữ như phát biểu của nguồn, không chuyển thành expert approval trong hệ thống.

Migration **cục bộ** `20261210044136_question_import_source_payload.sql` thêm nullable
`question_import_items.source_payload` JSONB vào receipt đang có RLS/append-only.
Importer lưu đúng các trường JSON được cung cấp, giữ khác biệt missing/null/empty list
và khoảng trắng. Không cập nhật receipt cũ để chế tạo lịch sử: các receipt có trước
migration giữ NULL, chạy lại cũng không backfill. Hash item dùng snapshot exclude_unset
để tương thích hash của ngân hàng cũ không có optional metadata.

Không thay các trường vận hành/DB revision bằng content_version. Code snippet riêng
được tôn trọng khi trường hiện diện (kể cả null); chỉ legacy item thiếu trường mới
dùng cách trích fenced code cũ. Mã câu, họ, options/key, giải thích và provenance nguyên
gốc nằm trong receipt; JSON/ZIP nguồn lưu nguyên byte ở output ignored. Các trường
phục vụ giao diện được chiếu sang question_versions; bộ Muse này đã được đối chiếu
projection với chính JSON nguồn sau import local.

Migration không thêm role/grant, không mở API learner, không tạo tham số hay review.
Receipt có kiểm tra object/ID/data_class và kiểu của hai trường lịch sử. JSONB giữ giá trị
JSON, không giữ thứ tự key hoặc định dạng byte; bản file nguồn/hash là chứng cứ byte gốc.

## Dry-run và PostgreSQL local

Private wrapper tại `output/research/iterprep-question-bank-v0.3.2-import/` gồm manifest,
source nguyên vẹn, ZIP đầu vào và QA riêng; toàn bộ bị Git ignore.

```powershell
backend/.venv/Scripts/python.exe scripts/import_questions.py output/research/iterprep-question-bank-v0.3.2-import/manifest.json --report tmp/muse-dry-run.json
```

Mặc định chỉ kiểm tra file, không mở DB. `--database-check` thực thi rồi rollback;
`--apply` là chế độ ghi local riêng, không dùng đồng thời hai flag. Chế độ DB cần
`--actor <uuid>` và `ITERPREP_IMPORT_DATABASE_URL` tới DB đã migrate với dedicated
login tn_content_api. Không tải backend/.env. Chỉ loopback, chặn query host/hostaddr/service
override và pin địa chỉ loopback khi connect để PGHOSTADDR không đổi đích kết nối.

QA đã dùng PostgreSQL 19.0 / PGlite 0.6.2 local qua stdio, không SQLite và không Cloud.
Docker daemon hiện không sẵn. Đây không phải kiểm thử server PostgreSQL native qua TCP
hoặc psycopg login; cách kết nối local có unit/security test riêng. Không suy kết quả
WASM thành kiểm chứng deployment native, concurrency hoặc production.

Harness SQL tự viết từ các fixture literal đã đọc, đối chiếu với phương án được chọn
trong chính JSON nguồn; không chạy tùy ý script/code đính kèm. Đủ 12/12 câu SQL, 29
assertion qua: JOIN, HAVING/COUNT/NULL, FK, rollback, index planner, DISTINCT, GROUP BY,
NOT IN/NOT EXISTS và các ràng buộc UNIQUE/PRIMARY KEY. Không đo tốc độ truy vấn production
và không suy từ test SQL sang giá trị đo lường của câu hỏi.

Chính 72 câu đã qua preview rollback, fault injection audit rollback, commit local
tạm và replay 72/72 không tạo trùng. Readback source_payload bằng sâu JSON đầu vào,
metadata đúng 59/13, projection options/key/stem/explanation/code khớp. Không có ai_run
giả, expert review, IRT hoặc framework được tạo. DB disposable đóng sau kiểm tra; chưa
lưu ngân hàng vào một server local chạy lâu dài. Kết quả chi tiết ở qa/ trong gói riêng tư.

## Ranh giới bàn giao

Không áp migration hoặc import Supabase Cloud; không commit/push ngân hàng có đáp án.
Hai migration Question Bank cần được review và triển khai ở một bước được cho phép riêng.
Chưa chuyển sang Rasch/EAP Engine trong nhiệm vụ này; thẩm định chuyên gia, hiệu chuẩn,
pilot thực tế và công bố framework còn ở các giai đoạn tiếp theo.

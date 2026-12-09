# Content API — danh mục và khung năng lực

Tiền tố `/v1/admin/content`, bearer là Supabase **user access token**. URL admin
không tự cấp quyền: mỗi transaction kiểm tra trạng thái ACTIVE và role hiện hành
trong PostgreSQL. JWT user metadata không cấp quyền. Không có endpoint tự nâng quyền.

## Quyền và kết nối

| Người gọi | Quyền |
| --- | --- |
| Chưa đăng nhập / token sai | 401 |
| Learner / account LOCKED / role đã thu hồi | 403 |
| Admin | Đọc/sửa danh mục, tạo/sửa/xóa bản nháp, clone và retire |
| Expert | Các thao tác trên và công bố khung với thông tin duyệt |

Admin muốn công bố phải có thêm grant expert hợp lệ trong DB. Không bắt buộc người
duyệt khác tác giả ở giai đoạn này. Role chỉ được cấp bằng quy trình quản trị có
kiểm soát; đăng nhập Google/GitHub vẫn chỉ bootstrap learner như trước.

Runtime sử dụng `CONTENT_DATABASE_URL` với `tn_content_api`, chỉ SET `tn_content`,
NOINHERIT/NOBYPASSRLS và TLS verify-full. Identity/Learning không dùng chung login.
Provision sau khi apply migration:

```powershell
backend/.venv/Scripts/python.exe scripts/provision_identity_db.py --module content
```

Password chỉ lưu tại `backend/.env` ignored; script không in hoặc tự rotate login
đã có. Mỗi pool tối đa 4 connection, transaction-local role/user; commit/rollback
đều bỏ context. Endpoint thiếu cấu hình/DB không sẵn sàng trả 503.

## Danh mục

| Endpoint | Nội dung |
| --- | --- |
| `GET /roles` | Năm vị trí đã chọn, gồm id/code/name/is_active; không thêm vị trí ngoài phạm vi hiện tại |
| `GET /technologies` | Danh sách code/name/is_active |
| `POST /technologies` | Tạo bằng code/name, trả 201 |
| `PATCH /technologies/{code}` | Sửa name hoặc is_active |
| `GET /skills` | Danh sách id/code/name/description/misconceptions/is_active |
| `POST /skills` | Tạo bằng code/name, tùy chọn description và misconceptions (list chuỗi), trả 201 |
| `PATCH /skills/{id}` | Sửa metadata hoặc is_active; description có thể null |

Code bất biến, chữ thường/số/gạch dưới, bắt đầu bằng chữ, dài tối đa 64. Tên tối
đa 160 ký tự, không rỗng hoặc chứa control character. Description tối đa 4.000 ký
tự; misconceptions tối đa 50 chuỗi, mỗi chuỗi 1–500 ký tự. Không nhận trường lạ.
PATCH cần ít nhất một thay đổi. Tạo code trùng trả 409; không tìm thấy trả 404.

Hai danh sách hỗ trợ `limit` (mặc định 50, tối đa 100), `cursor`, `active=true|false`.
Phản hồi `{"items":[],"next_cursor":null}`. Công nghệ sắp theo code (cursor là code),
kỹ năng theo UUID (cursor là UUID). Không xóa vật lý taxonomy qua API: dùng is_active.

Tên/nội dung taxonomy từng nằm trong khung đã công bố được giữ nguyên, kể cả khi
khung đã retired. Cần đổi ý nghĩa thì tạo code mới. Muốn tắt taxonomy đang có khung
PUBLISHED phải retire khung trước. DB trigger bảo vệ các điều này; xung đột trả 409.
Audit danh mục giữ trường đã sửa, không copy toàn bộ nội dung. Công nghệ dùng UUID
audit xác định từ code, đồng thời lưu code để tra cứu, vì bảng này có khóa text.

## Vòng đời khung

| Endpoint | Nội dung |
| --- | --- |
| `GET /frameworks` | Tất cả trạng thái; lọc status, role_id, level, technology; limit/cursor UUID |
| `GET /frameworks/{id}` | Chi tiết, kỹ năng/weight/target, version/revision và thông tin duyệt |
| `POST /frameworks` | Tạo DRAFT; bắt buộc Idempotency-Key UUID; version do server cấp; trả 201 |
| `PUT /frameworks/{id}/skills` | Thay toàn bộ kỹ năng của DRAFT cùng expected_revision |
| `DELETE /frameworks/{id}` | Chỉ xóa DRAFT, body expected_revision; trả 204 |
| `POST /frameworks/{id}/clone` | Body expected_revision, header Idempotency-Key; tạo DRAFT phiên bản kế tiếp; trả 201 |
| `GET /frameworks/{id}/publication-check` | Kiểm tra cấu trúc trước công bố, trả ready/issues và revision |
| `POST /frameworks/{id}/publish` | Expert duyệt bằng expected_revision và approval_note |
| `POST /frameworks/{id}/retire` | Retire PUBLISHED bằng expected_revision, giữ nguyên nội dung và thông tin duyệt |

Ví dụ body tạo khung (ID và số dưới đây chỉ minh họa định dạng, không phải nội dung
hoặc ngưỡng đo đã thẩm định):

```json
{
  "career_role_id": "11111111-1111-4111-8111-111111111111",
  "level": "FRESHER",
  "technology": "technology_code",
  "skills": [
    {
      "skill_id": "22222222-2222-4222-8222-222222222222",
      "weight": 1.0,
      "target_theta": 0.0,
      "is_required": true
    }
  ]
}
```

Không nhận tác giả/version/status/approval từ client khi tạo. Tác giả lấy từ token
đã xác minh. Trọng số phải dương/hữu hạn, target_theta hữu hạn và bắt buộc cung cấp;
không tự sinh theo cấp độ. Tối đa 200 kỹ năng, không trùng skill_id. Cho phép nháp
chưa có kỹ năng; chưa được công bố. Vị trí/cấp độ/công nghệ của một bản nháp là định
danh, cần đổi thì tạo bản nháp mới. `version` phân biệt các khung cùng tổ hợp;
`revision` chống ghi đè khi sửa một bản nháp, không phải phiên bản đo mới.

PUT skills nhận `{"expected_revision":1,"skills":[...]}`. Mỗi thay đổi DRAFT tăng
revision; bản sửa cũ trả 409 `revision_conflict`, nội dung trước đó được giữ nguyên.
Clone có thể từ DRAFT/PUBLISHED/RETIRED nhưng luôn là DRAFT mới, revision=1, chưa duyệt.
Tạo/clone cùng key và payload trả receipt cũ; khác payload trả 409 idempotency_conflict.
Receipt là snapshot, có thể cũ sau khi resource đã sửa/xóa: đọc lại detail để lấy
trạng thái hiện tại, không dùng replay làm nguồn dữ liệu sống.

Công bố yêu cầu DRAFT, ít nhất một kỹ năng, toàn bộ taxonomy active, chưa có khung
PUBLISHED cho cùng tổ hợp. Client gửi `{"expected_revision":1,"approval_note":"..."}`.
Backend/DB ghi approved_by từ expert hiện tại, published_at từ giờ DB; approval_note
không rỗng, tối đa 2.000 ký tự. Lỗi kiểm tra trả 422 publication_not_ready cùng issues;
khác trạng thái trả 409 framework_state_conflict. Công bố thành công tăng revision.

Không tự retire bản đang công bố. Muốn thay phiên bản: clone → sửa/kiểm tra → retire
bản cũ → công bố bản mới. Trong khoảng giữa hai request có thể chưa có khung cho
người mới chọn. Người có mục tiêu cũ vẫn giữ đúng framework/version và xem lịch sử.
Khung PUBLISHED/RETIRED không sửa/xóa và không đảo trạng thái; taxonomy đi kèm giữ
nguyên ý nghĩa. DB partial unique index đảm bảo một PUBLISHED cho mỗi tổ hợp.

Transaction dùng khóa theo họ khung, khóa parent và taxonomy theo thứ tự cố định;
thay kỹ năng, revision, receipt/audit cùng commit hoặc rollback. Không có API ghi
assessment/result qua capability Content.

## Phạm vi kiểm tra

Publication-check chỉ kiểm tra khả năng **công bố khung để chọn mục tiêu**. Nó không
chứng minh ngân hàng câu đủ, tham số đã hiệu chỉnh hoặc người học đủ điều kiện mở
đánh giá. Assessment readiness/chấm điểm vẫn thuộc bước tiếp theo. Ghi chú duyệt
cần do chuyên gia cung cấp từ tài liệu phù hợp; fixture không được dùng làm bằng
chứng khoa học hoặc dữ liệu production.

Ngày 08/12/2026: 116 test backend qua (14 integration test repository SQL thật trên
PGlite với Auth stub), 44 test schema qua. Kiểm thử có role hiện hành/LOCKED, admin
không được publish, idempotency, revision cũ, trạng thái, lịch sử, taxonomy bất biến,
rollback audit và HTTP validation. Chưa đo concurrency nhiều connection/tải thực.

Migration `20261208113054` đã áp dụng Cloud, tám history local/remote khớp. Preflight
và smoke sau apply trong `supabase/verification/content-rollback.sql` đều qua, rollback
cả fixture và quyền SET ROLE tạm. Login Content thật đã kết nối TLS/pool và xác minh
learner nhận 403; HTTP + Cloud repository kiểm tra với Principal override, chưa phải
token thật từ Admin Web. Advisors không có lỗi mới, còn WARN bảo vệ mật khẩu rò rỉ
của luồng Auth chưa dùng mật khẩu. Cloud vẫn có 0 công nghệ/kỹ năng/khung.

Ngày 09/12/2026: Admin Web đã nối Supabase Auth/API, có ba màn quản lý và đầy đủ
form/vòng đời khung. Analyzer/18 test/Web release qua; chưa xác minh đăng nhập thật,
callback allowlist và mutation từ browser tới Cloud. Không có luồng grant role UI
hoặc quyền tự cấp; xem [Admin Web](../admin_web/README.md) để chạy và kiểm tra.

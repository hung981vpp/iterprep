# Backend API — Identity và mục tiêu nghề nghiệp

API quản trị danh mục/khung nằm tại `/v1/admin/content`; xem [Content API](content-api.md)
cho quyền, DTO, revision/idempotency, công bố và lịch sử.

FastAPI chạy độc lập trong `backend/`, tiền tố API `/v1`. Local:
`http://127.0.0.1:8000/docs`. Triển khai vẫn là Compose/Caddy trên VPS và
Supabase Cloud; schema và login Identity đã có trên Cloud, chưa triển khai VPS.

## Xác thực và tài khoản hiện tại

Flutter đăng nhập Google/GitHub qua Supabase như hiện tại. Gửi **Supabase access
token** trong `Authorization: Bearer <access_token>` khi gọi API. Google ID token,
GitHub token, publishable key và service-role key không thay thế user access token.

`GET /v1/me` không nhận user ID từ client. Danh tính lấy từ token đã xác minh:

```json
{
  "id": "11111111-1111-4111-8111-111111111111",
  "email": "learner@example.test",
  "display_name": "Người học",
  "avatar_url": "https://example.test/avatar.png",
  "account_status": "ACTIVE",
  "roles": ["learner"]
}
```

Tên, trạng thái và quyền lấy từ PostgreSQL trên mỗi request qua `AccountRepository`;
tên JWT không ghi đè tên trong database. Email/avatar có thể null, hiện lấy từ phiên
Auth để hiển thị. Không trả access/refresh token, toàn bộ metadata hoặc session ID.
`user_metadata` không cấp quyền quản trị. Thu hồi role/khóa account có hiệu lực ở
request sau với cùng access token, không cần đợi token refresh.

| Trạng thái | Ý nghĩa |
| --- | --- |
| 200 | Token hợp lệ, hồ sơ tồn tại và ACTIVE; trả hồ sơ + quyền DB hiện hành |
| 401 | Thiếu/sai bearer, chữ ký sai, token hết hạn, sai issuer/audience, thiếu claim hoặc không phải phiên người dùng |
| 403 | `account_locked` hoặc `account_unavailable` (profile không còn tồn tại) |
| 503 | `auth_unavailable` hoặc `database_unavailable` khi cấu hình/dịch vụ không sẵn sàng |

Lỗi dùng `{"detail":{"code":"invalid_access_token","message":"..."}}` hoặc
`auth_unavailable`. HTTP 401 có `WWW-Authenticate: Bearer`; HTTP 503 có
`Retry-After: 5`. Phản hồi tài khoản/lỗi xác thực có `Cache-Control: no-store`.

Backend xác minh ES256/RS256 với JWKS tại origin Supabase được cấu hình, kiểm tra
`iss`, `aud=authenticated`, `exp`, `iat`, `sub` UUID, `session_id` UUID,
`role=authenticated` và `is_anonymous=false`. Không lấy URL tải khóa từ JWT.
Không hỗ trợ HS256/legacy JWT secret trong adapter này.

JWKS cache 5 phút, timeout 5 giây. Không cache riêng từng khóa vô thời hạn.
Unknown `kid` có cooldown refresh 30 giây để hạn chế truy vấn lặp; khóa mới có thể
chờ hết khoảng này. Supabase còn có cache ở edge; việc thu hồi khóa không tức thì
ở backend. [Tài liệu Supabase JWT](https://supabase.com/docs/guides/auth/jwts)
và [signing keys](https://supabase.com/docs/guides/auth/signing-keys).

JWT được xác minh cục bộ; `/v1/me` sau đó đọc trạng thái và quyền trong DB. Khóa/xóa
hồ sơ được chặn dù JWT còn hạn. Chưa kiểm tra từng `session_id` trong Auth sessions:
đăng xuất đơn thuần không bảo đảm thu hồi access token còn hạn. API nghiệp vụ sau
này vẫn cần kiểm tra owner/role trong transaction; `/v1/me` không thay cho các bước đó.

Pool dùng login `tn_identity_api` NOINHERIT/NOBYPASSRLS, chỉ SET được capability
`tn_identity`. Không dùng credential quản trị. Mỗi transaction đặt role và user ID
đã xác minh bằng `SET LOCAL`/`set_config(..., true)`; commit/rollback đều xóa context.
Pool kiểm tra tên login/flags/capability trước khi dùng connection. Tối đa 4 connection,
queue 16, timeout 5 giây. TLS luôn `verify-full` với CA Supabase đóng gói trong app.

## Chạy và kiểm thử

Từ gốc repo, chỉ tạo `.env` nếu chưa có:

```powershell
backend/.venv/Scripts/python.exe -m pip install -e "./backend[dev]"
Copy-Item backend/.env.example backend/.env
cd backend
.venv/Scripts/python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

`SUPABASE_URL` là origin HTTPS, không thêm `/auth/v1`. Không cần service-role/JWT secret.
API hồ sơ cần `DATABASE_URL` của login Identity riêng. Cấu hình local đã provision;
password chỉ nằm trong `.env` ignored, không in ra và không nằm trong migration.
`/health` vẫn là process liveness khi thiếu Auth/DB; API cần dependency trả 503.

Kiểm thử từ `backend/`:

```powershell
.venv/Scripts/python.exe -m ruff check app tests
.venv/Scripts/python.exe -m ruff format --check app tests
.venv/Scripts/python.exe -m pytest -q
```

Test tạo khóa EC/RSA riêng để kiểm tra chữ ký, claim, metadata, lỗi mạng,
cache/rotation/revocation và từ chối token giả. Probe ngày 2026-12-08 đã lấy JWKS
ES256 từ project Cloud thật và xác nhận API từ chối chữ ký giả dùng cùng `kid`.
Đã thử dedicated login đọc Cloud thật, RLS theo user và pool reset sau cả commit/lỗi.
HTTP `/v1/me` → service → repository → Cloud trả 200 với override danh tính đã xác minh;
đây không phải request bằng access token thật từ mobile. Flutter đã có adapter API;
chưa xác minh đường truyền từ thiết bị tới backend bằng token thật.
Token hợp lệ/giả/hết hạn và trạng thái account/role thay đổi có test độc lập.

## Sửa tên hiển thị

`PATCH /v1/me` nhận `{"display_name":"Tên mới"}` và trả cùng DTO với GET.
Tên được trim, dài 1–120 ký tự, không chứa control character. Không nhận `id`,
`roles`, email hoặc trạng thái tài khoản. Hồ sơ, tên và audit ghi trong một transaction;
LOCKED/không còn hồ sơ trả 403. Tên trong Supabase user metadata không bị sửa.

## Danh mục và mục tiêu

Các endpoint dưới đây yêu cầu access token đã xác minh và quyền learner hiện hành
trong DB. Login runtime `tn_learning_api` chỉ SET được `tn_learning`, NOINHERIT,
NOBYPASSRLS; cấu hình riêng `LEARNING_DATABASE_URL`, cùng TLS verify-full và giới
hạn pool như Identity. Không dùng Identity login hoặc credential quản trị thay thế.

| Endpoint | Dữ liệu |
| --- | --- |
| `GET /v1/catalog/roles` | Vị trí active: id, code, name |
| `GET /v1/catalog/technologies` | Công nghệ active: code, name |
| `GET /v1/catalog/frameworks` | Chỉ PUBLISHED, vị trí và công nghệ active |
| `GET /v1/catalog/frameworks/{id}` | Chi tiết khung đã công bố, kỹ năng/trọng số/target và version; thiếu/không khả dụng trả 404 |
| `GET /v1/goals` | Mục tiêu của chính người gọi, gồm framework/version, is_current và created_at |
| `POST /v1/goals` | Chọn `{"framework_id":"<uuid>"}`, bắt buộc header `Idempotency-Key: <uuid>` |

Hai API danh sách khung/mục tiêu trả `{"items":[],"next_cursor":null}`, mặc định
`limit=50`, tối đa 100. Dùng `cursor` từ trang trước. Khung sắp theo UUID; mục tiêu
theo created_at rồi UUID giảm dần. Cursor mục tiêu không thuộc người gọi trả 422.
Danh sách khung hỗ trợ `role_id`, `level=INTERN|FRESHER|JUNIOR`, `technology` (code).

Chọn mục tiêu có khóa transaction theo user; cùng key/nội dung trả lại receipt ban
đầu, cùng key/khác framework trả 409. Chuyển mục tiêu, receipt và audit commit/rollback
cùng nhau. Mỗi người có một mục tiêu hiện tại; chọn lại framework cũ dùng lại mục
tiêu trong lịch sử. Khung đã retired còn xuất hiện trong lịch sử, không được chọn mới.
Receipt replay không đổi mục tiêu hiện tại và có thể mô tả trạng thái cũ: client
đọc lại `GET /goals` sau POST, không lấy receipt làm nguồn trạng thái hiện tại.

Frontend tự lấy/refresh Supabase access token, gắn bearer bằng Dio; không tự retry
POST. Key được giữ cho cùng mục tiêu khi lỗi mạng/đọc lại chưa thành công. Cache
riêng trong bộ nhớ bị thay khi đổi tài khoản; response trả muộn sau logout bị loại.
`goal.v1` cũ giữ nguyên, không tự upload hoặc coi là mục tiêu thật của user mới.
Lỗi API có nút thử lại; provider không tự retry ẩn. Màn tài khoản sửa tên DB,
màn mục tiêu chỉ hiển thị tổ hợp từ khung đã công bố và có lịch sử riêng.

## Bằng chứng và bước tiếp theo

Flutter nhận địa chỉ qua `API_BASE_URL` trong file dart-define của môi trường,
ví dụ `https://api.<domain>/v1`. `http://localhost:8000/v1` chỉ trỏ đúng máy
đang chạy app; trên iPhone nó không trỏ về Windows. Khi triển khai dùng URL HTTPS
của Caddy/VPS; thay dart-define cần khởi động lại phiên chạy với cấu hình đó.

Ngày 08/12/2026: 116 test backend qua, gồm 14 test chạy SQL repository thật trên
PGlite/PostgreSQL với RLS và Auth stub; 44 test schema riêng. Có kiểm tra pagination,
draft/retired, replay/conflict, owner, rollback audit/receipt và khóa tài khoản.
Đây không phải phép đo concurrency trên nhiều connection.

Smoke HTTP + repository + Supabase Cloud thật (override Principal đã xác minh)
trả 200 cho me, roles (5), technologies (0), frameworks (0), goals (0).
Chọn framework không tồn tại trả 404; Learning pool reset context sau lỗi SQL.
Không seed dữ liệu giả lên Cloud. Migration thứ bảy `20261208103839` đã áp dụng,
history local/remote khớp. Login Learning đã provision vào `.env` ignored. Migration
Content thứ tám và login tương ứng cũng đã có; xem `content-api.md`.

Schema 33 bảng và migration phân quyền/context đã áp dụng, smoke rollback Cloud đã
qua. Tiếp theo cần địa chỉ API HTTPS dùng được từ thiết bị (VPS/Caddy), xác minh
access token thật từ mobile, và chuẩn bị/công bố khung có chuyên gia duyệt.
Assessment tiếp tục sở hữu chấm điểm/kết quả; chưa có API đo năng lực hoặc AI.

# IterPrep Admin (`iterprep-admin`)

Ứng dụng Flutter Web riêng, dùng Riverpod và GoRouter. Chạy bằng cổng 8081
theo [README gốc](../README.md).

Giao diện sử dụng trực tiếp [Kite UI](packages/kite_ui/README.md), có sidebar,
menu, bảng dữ liệu và form gốc của template, tiếng Việt và Be Vietnam Pro.
Xem [phạm vi tích hợp, license và kiểm thử](../docs/admin-kite-integration.md).

Sidebar, màn đăng nhập và favicon dùng logo IterPrep gốc. Nếu chỉ khôi phục assets
cho Admin, chạy từ repo root trước Flutter:
`python scripts/assets/download.py --app admin_web --include mobile/assets/branding/app-logo-v1.png`.
Logo được bundle khi build; không tải ảnh từ R2 trong lúc sử dụng Admin.

Đã nối Supabase Google/GitHub (PKCE), khôi phục phiên, đăng xuất local và FastAPI
bằng Supabase access token. `/v1/me` quyết định quyền admin/expert; learner/LOCKED
không thấy nội dung quản trị. Backend tiếp tục kiểm tra quyền trên mỗi thao tác.
Client không tự cấp vai trò và không dùng user metadata để phân quyền.

Màn đã hoạt động: **Công nghệ**, **Kỹ năng**, **Khung năng lực**. Có tạo/sửa danh mục,
active/inactive, tìm kiếm/lọc, tạo nháp với các mục tiêu kỹ năng do chuyên gia nhập,
clone/version, sửa với expected_revision, xóa nháp, publication-check, công bố và
retire có xác nhận. Chỉ expert có nút công bố. Nội dung đã công bố chỉ đọc;
bản sửa cũ giữ lại biểu mẫu và báo cần tải lại. Nguồn/ingestion, câu hỏi/review,
release luyện tập, phản ánh, tài khoản, audit và provider/config/index đã nối các
hợp đồng backend hiện có; chúng hiển thị trạng thái không khả dụng nếu runtime thiếu cấu hình.

## Chạy local

Từ gốc repo mở backend bằng Python trong `backend/.venv`, sau đó từ `admin_web/`:

```powershell
Copy-Item config/development.example.json config/development.json
# Điền SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY và API_BASE_URL công khai.
E:/DATN/xcross/flutter.cmd run -d web-server --web-hostname=localhost --web-port=8081 --dart-define-from-file=config/development.json
```

Trên máy hiện tại file ignored `config/development.json` đã có Project URL và
publishable key người dùng cung cấp, API `http://localhost:8000/v1`. Không ghi đè
file đã cấu hình. Web tại `http://localhost:8081`; backend chấp nhận CORS origin này.
Phải giữ đúng hostname/cổng hoặc cập nhật CORS và allowlist tương ứng.

Launcher từ gốc repo: `powershell -ExecutionPolicy Bypass -File scripts/debug-admin.ps1`.
Giữ terminal tương tác mở để dùng `r`/`R`, `q` để dừng. Launcher chọn Flutter portable
ở thư mục xcross cạnh repo, không tải tool/cache sang ổ khác.

Backend local có launcher `scripts/debug-backend.ps1`: kiểm tra tải JWKS trước khi
chạy uvicorn có reload. Khi chạy qua Codex, process backend cần quyền mạng tới
Supabase Auth và pooler PostgreSQL; chỉ `/health`/CORS thành công chưa đủ. Ngày
09/12 đã gặp sandbox chặn socket (WinError 10013), làm request `/me` có bearer trả
503; đã mở lại backend có mạng. Không đổi certificate validation hoặc quyền DB.

Supabase → Authentication → URL Configuration → Redirect URLs cần cho phép chính xác
`http://localhost:8081/auth/callback`. Khi deploy thêm URL HTTPS cùng path tại origin
Admin Web. Không sửa callback Google/GitHub `/auth/v1/callback` về địa chỉ Flutter.
Web phục vụ ở root và server cần fallback `/auth/callback` về `index.html`.
Callback chỉ chấp nhận PKCE code/error ở đúng origin/path, không nhận implicit token
fragment. SDK thực hiện exchange, không tự trao đổi code lần thứ hai trong router.

Session Web nằm ở browser storage với prefix riêng `tn247.admin.<project-host>`.
Không lưu user profile/role/content vào preferences. Repository được thay theo user;
late response sau logout bị bỏ. API 401/403 đóng nội dung, có kiểm tra lại quyền hoặc
đăng xuất. Không có retry POST tự động; tạo/clone giữ key cho cùng request sau lỗi
mạng và tải lại detail sau receipt để lấy revision mới nhất. Danh sách đọc hết các
trang server, không dừng âm thầm ở 50/100 dòng.

`lib/app/`: bootstrap, shell và registry ghép các feature.
`lib/core/config/`, `lib/core/theme/`: cấu hình client công khai và theme.
`lib/shared/`: metadata điều hướng và widget trạng thái trống dùng chung.
`lib/features/auth/{domain,data,presentation}/`: Auth, profile DB và access gate.
`lib/features/content/{domain,data,presentation}/`: hợp đồng/adapter Content API,
controller mutation và các biểu mẫu; route skills/frameworks/technologies trỏ vào đây.
`lib/core/network/`: Dio gắn bearer, kiểm tra user và lỗi đã làm sạch.

Mười một feature có điểm đăng ký route riêng. Khi triển khai nghiệp vụ, thay placeholder
trong route của feature đó; thêm `data/` và `domain/` khi có dữ liệu/quy tắc thực tế.
Tests shell/điều hướng/nghiệp vụ nằm trong `test/app/`; SDK và Dio/repository ở `test/data/`.

Kiểm tra quyền phía máy chủ trước khi nối nghiệp vụ. Admin không mặc định được
duyệt câu hỏi; quyền Content Expert phải được cấp riêng.

## Kiểm tra và giới hạn

### Xem tốc độ tải bằng bản release

Flutter debug tải Dart SDK/module loader để hot reload, không dùng để đánh giá
cold start. Dùng bản tối ưu từ gốc repo, trong terminal riêng:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build-admin.ps1 -Target local
backend/.venv/Scripts/python.exe scripts/preview-admin.py --port 8081
```

Dừng debug Web đang dùng cổng 8081 trước khi mở preview; giữ backend chạy riêng.
Build local dùng `config/development.json` và chỉ ghi `admin_web/build/web-local`.
Preview chỉ phục vụ thư mục này, không đọc `build/web` hoặc bản production.

Build để deploy production dùng file riêng `admin_web/config/production.json`
(ignored; tạo từ `production.example.json`, chỉ chứa cấu hình client công khai):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build-admin.ps1 -Target production
```

Output production chỉ nằm tại `admin_web/build/web-production`; khi deploy đóng gói
nội dung thư mục này. Hai lệnh không tự deploy, không đổi callback/CORS hoặc ghi đè
cấu hình của nhau. Chạy lần lượt nếu cần cả hai; không chạy Flutter build song song
trong cùng app vì Flutter vẫn dùng chung cache biên dịch. Không dùng output mặc định
`build/web` cho preview/deploy.

Preview bind IPv4/IPv6 loopback, giữ origin `http://localhost:8081`, callback và
storage đăng nhập. API local dùng `http://127.0.0.1:8000/v1` tránh fallback IPv6
khi backend chỉ bind IPv4. Khi sửa UI tiếp tục dùng debug launcher để hot reload.

Preview nén gzip, cache immutable chỉ cho tên tệp có content hash. Index/bootstrap
và CanvasKit không hash luôn revalidate; không cache quyền/tài khoản/API. Missing
asset trả 404, deep link/callback fallback index. Access log tắt để không ghi OAuth
code trong URL. Engine được bundle local. HTML loading gỡ ở Flutter first frame.

Kite/shadcn dùng deferred localization; Flutter 3.50.2 chưa hỗ trợ
`--web-content-hash` với các imports này. Bản build trên dùng file không hash,
được preview revalidate, gồm cả deferred chunks.

Đo HTTP local ngày 09/12: JS 857.368 byte gzip, khoảng 197 ms; CanvasKit Chromium
2.076.950 byte gzip, khoảng 536 ms; callback 200, cache revalidation JS 304.
Đây là tải tệp ở máy này, chưa phải thời gian browser first-frame. API Cloud đo qua
Principal override khoảng 0,37 giây khi ấm, 0,8–0,9 giây lượt đầu. Analyzer và 18
test Admin qua sau thay đổi; số đo lưu trong `tmp/` ignored.

Ngày 09/12/2026: analyzer sạch, 18 test qua (11 widget và 7 adapter/SDK), Web release
build thành công. Có responsive desktop/hẹp/ngang với chữ lớn và các ca chưa đăng
nhập, learner, 403/thu hồi quyền, logout, loading/error/empty/retry, validation,
chặn gửi lặp, revision conflict, explicit weights, publish/retire, PKCE, refresh,
pagination và idempotency. Fixture chỉ trong test, không seed Cloud.

HTTP local backend/CORS origin 8081 qua, OAuth authorize Cloud trả 302 tới GitHub.
Đây chưa xác nhận callback allowlist, đăng nhập người dùng thật hoặc mutation từ
trình duyệt tới Cloud. Kênh điều khiển trình duyệt không khả dụng trong lượt này;
đã thấy access gate qua ảnh người dùng, chưa kiểm tra các form quản trị thật trong
browser. Browser đã gọi `/me` nhưng ban đầu trả 503 do sandbox backend; đã khởi động
lại có mạng và xác minh live JWKS + từ chối chữ ký giả 401. Chưa cấp admin/expert
cho tài khoản thật hoặc xác nhận kết quả kiểm tra quyền bằng phiên người dùng.
Build local nằm tại `build/web-local`, production tại `build/web-production`.
Các số đo ngày 09/12 bên trên là lịch sử. API contract: [content-api.md](../docs/content-api.md).

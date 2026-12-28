# IterPrep

Ứng dụng ôn phỏng vấn IT và đánh giá năng lực theo mục tiêu nghề nghiệp.
Người học chọn vị trí, cấp độ và công nghệ, làm bài đánh giá, xem hồ sơ năng lực,
ôn tập và trò chuyện với trợ lý AI. Web Admin dành cho quản trị viên và chuyên gia
quản lý nội dung, tài khoản và cấu hình hệ thống.

Dự án đang được phát triển và thử nghiệm. **Đánh giá thăm dò không phải kết quả
năng lực đã hiệu chuẩn**; có mã triển khai không đồng nghĩa mọi dịch vụ đã được
cấu hình hoặc bật trên production.

## Các ứng dụng

| Thành phần | Công nghệ | Vai trò |
| --- | --- | --- |
| [Mobile](mobile/README.md) | Flutter, Cupertino UI, Riverpod, GoRouter, Dio | App Android/iOS cho người học |
| [Admin Web](admin_web/README.md) | Flutter Web, Kite UI, Riverpod | Quản trị nội dung và vận hành |
| [Backend](backend/README.md) | FastAPI, Pydantic, PostgreSQL | API có xác thực và phân quyền theo module |

Mobile dùng Warm Editorial với tông nâu/kem, Liquid Glass và Google Sans đóng gói
offline. Admin sử dụng Kite UI và cùng font Google Sans. Android Application ID
và iOS Bundle ID là `click.hwungg.iterprep`.

## Tính năng và phạm vi hiện tại

| Khu vực | Đã có trong mã nguồn | Điều kiện hoặc giới hạn |
| --- | --- | --- |
| Tài khoản và mục tiêu | Supabase Auth, khôi phục phiên, chọn mục tiêu theo vị trí/cấp độ/công nghệ, lịch sử mục tiêu | API dùng các kết nối database riêng; tài khoản quản trị cần quyền được cấp |
| Trang chủ và Cá nhân | Dashboard học tập, mục tiêu hiện tại, hoạt động gần đây, hồ sơ, trợ giúp, giao diện sáng/tối và xác nhận đăng xuất | Hiển thị dữ liệu API thật; lỗi tải không được coi là chưa có mục tiêu |
| Đánh giá | Readiness, phiên đánh giá, trả lời, tạm dừng/tiếp tục, lịch sử và luồng thăm dò Backend Python/Fresher | Cần đợt thăm dò/khung/ngân hàng đủ điều kiện; không tự điền theta hoặc giả hiệu chuẩn |
| Năng lực và ôn tập | Engine Rasch 1PL/Grid EAP, hồ sơ năng lực, lộ trình, nhiệm vụ luyện tập và đánh giá lại | Công bố kết quả chính thức phụ thuộc dữ liệu và điều kiện đo lường; AI không được sửa điểm |
| AI Agent | Chat thật qua backend, SSE streaming, Markdown/code, dừng trả lời, sao chép và cuộn tới tin mới nhất | Bật riêng ở máy chủ; lịch sử chat hiện ở bộ nhớ theo tài khoản, chưa đồng bộ nhiều thiết bị; chưa thao tác app bằng tool |
| Web Admin | Tổng quan, tài khoản/quyền, công nghệ, kỹ năng, khung, câu hỏi, kiểm duyệt, nguồn, phản ánh, cấu hình và nhật ký | Các API cần đúng quyền và cấu hình runtime; chỉnh sửa nội dung giữ phiên bản/lịch sử |
| Kết nối AI | Lưu kết nối, tải danh sách model và kiểm tra kết nối từ Admin | Kiểm tra kết nối không tự kích hoạt AI/RAG; worker, ngân sách và nguồn có điều kiện riêng |

Chi tiết theo giai đoạn và bằng chứng kiểm tra được ghi ở
[trạng thái triển khai](docs/implementation-status.md). Dữ liệu nghiên cứu, bài luyện
tập, thăm dò và đánh giá chính thức được giữ tách biệt. Ngân hàng có đáp án và dữ
liệu người tham gia không được đưa vào Git.

## Kiến trúc

```text
mobile/                 Ứng dụng Flutter cho người học
admin_web/              Ứng dụng Flutter Web quản trị độc lập
backend/                FastAPI chia module theo nghiệp vụ
supabase/migrations/    Schema, quyền và RLS được quản lý bằng migration
supabase/checks/        Kiểm thử database trên PGlite tạm
research/               Mô phỏng và thực nghiệm
scripts/                Launcher, build, kiểm tra và công cụ vận hành
deploy/                 Docker Compose, Caddy và quy trình triển khai
docs/                   Kiến trúc, API và hướng dẫn chuyên biệt
```

Supabase Cloud cung cấp Auth và PostgreSQL/pgvector. FastAPI kiểm tra JWT, vai trò
và quyền truy cập trên từng thao tác. Backend được triển khai bằng Docker
Compose/Caddy; mỗi module dùng login database giới hạn riêng, không dùng tài khoản
quản trị làm tài khoản runtime.

Cloudflare R2 phục vụ tài nguyên tĩnh công khai và có adapter lưu tài liệu nghiệp
vụ riêng. Bucket, khóa và quyền truy cập tài liệu cần cấu hình server-side;
database giữ metadata/object key, backend cấp URL truy cập có thời hạn.
Không dùng bucket ảnh công khai để chứa tài liệu riêng tư.

## Bắt đầu trên máy phát triển

Các lệnh dưới đây chạy từ thư mục gốc repository, trừ khi có `Push-Location`.

### 1. Công cụ và tài nguyên

- Flutter **3.50.2**, Dart **3.14.2**: phiên bản dùng trong CI và tương thích
  `cupertino_ui` của dự án.
- Python **3.12+** cho backend và công cụ assets.
- Node.js/npm cho bộ kiểm thử database; Android SDK/JDK cho Android.
- Trên máy Windows đã cấu hình portable, nạp môi trường trước các lệnh SDK:

```powershell
. 'E:\DATN\xcross\portable-env.ps1'
```

Ảnh được khôi phục từ manifest R2 công khai, không lưu trực tiếp trong Git:

```powershell
python scripts/assets/inventory.py --check
python scripts/assets/download.py
python scripts/assets/inventory.py --check --verify-local
```

Không cần khóa R2 để tải các assets này. Xem [hướng dẫn assets](docs/r2-assets.md)
và [danh mục tài nguyên](docs/asset-inventory.md); không sửa checksum để chấp nhận
nội dung tải sai.

### 2. Cấu hình local

Tạo file từ mẫu **chỉ khi chưa có**, giữ nguyên cấu hình đã dùng:

```powershell
if (!(Test-Path backend/.env)) {
    Copy-Item backend/.env.example backend/.env
}
if (!(Test-Path mobile/config/development.json)) {
    Copy-Item mobile/config/development.example.json mobile/config/development.json
}
if (!(Test-Path admin_web/config/development.json)) {
    Copy-Item admin_web/config/development.example.json admin_web/config/development.json
}
```

Hai client chỉ nhận URL API, Supabase publishable key và public OAuth client IDs.
Mật khẩu database, service-role key, khóa AI/R2 và keyring chỉ ở backend hoặc
công cụ vận hành, không được bundle vào app hay commit.

| Backend cần cấu hình | Mục đích |
| --- | --- |
| `SUPABASE_URL`, `DATABASE_URL` | Xác thực và tài khoản qua login `tn_identity_api` |
| `LEARNING_DATABASE_URL` | Danh mục/mục tiêu và Learning qua `tn_learning_api` |
| `CONTENT_DATABASE_URL` | Biên soạn nội dung qua `tn_content_api` |
| `ASSESSMENT_DATABASE_URL` | Phiên và kết quả qua `tn_assessment_api` |
| `AGENTS_DATABASE_URL`, `AI_CHAT_ENABLED`, `AI_CHAT_PROVIDER_ID` | Chat AI với provider đã lưu; cần keyring và policy hợp lệ |
| `RAG_DATABASE_URL`, biến R2 và cấu hình vận hành liên quan | Nhập nguồn/truy xuất khi sử dụng AI/RAG |

Không thay thế các login bằng nhau. Thiếu `LEARNING_DATABASE_URL` có thể khiến
`/v1/goals` trả 503 dù `/health` vẫn trả 200. Health chỉ xác nhận process đang chạy.
Xem [cấu hình runtime](docs/runtime-readiness.md) và
[thiết lập Auth](docs/auth-setup.md). Áp migration hoặc provision tài khoản Cloud
là bước vận hành riêng, không được thực hiện tự động khi chạy app.

### 3. Backend — cổng 8000

```powershell
python -m venv backend/.venv
Push-Location backend
.venv/Scripts/python.exe -m pip install -e '.[dev]' -c requirements-ai.lock
Pop-Location
./scripts/debug-backend.ps1
```

Backend local: `http://127.0.0.1:8000`, API prefix `/v1`, Swagger `/docs`.
Launcher đọc `backend/.env`, kiểm tra Supabase JWKS rồi chạy uvicorn có reload.
Phải có kết nối mạng tới Auth/PostgreSQL và đúng CORS origin của client.

### 4. Mobile — Android/iOS

```powershell
Push-Location mobile
flutter pub get
Pop-Location
./scripts/start-android-emulator.ps1
```

Trong terminal khác, chạy Pixel với **backend local**:

```powershell
./scripts/debug-android.ps1 -DeviceId emulator-5554 -ConfigPath config/development.json
```

Launcher tạo ADB reverse tới cổng API loopback. Giữ terminal debug mở để dùng
`r` (hot reload) hoặc `R` (hot restart); không cài lại/xóa dữ liệu cho mỗi lần sửa UI.
Mặc định launcher Android chọn `config/production.json`, vì vậy cần truyền
`-ConfigPath` rõ ràng khi chạy local. Đổi dart-defines cần build lại.

Nếu chỉ xem trước Mobile trên Web, từ `mobile/`:

```powershell
flutter run -d chrome --web-port 8080 --dart-define-from-file=config/development.json
```

Cổng **8080 là Mobile Web preview**, không phải backend. iOS trên Windows dùng
`scripts/debug-ios.ps1` và xcross portable; xem [Android debug](docs/android-debug.md)
và [iOS debug](docs/ios-debug.md). Kết quả chạy Web không thay cho kiểm tra native.

### 5. Admin Web — cổng 8081

```powershell
Push-Location admin_web
flutter pub get
Pop-Location
./scripts/debug-admin.ps1
```

Mở `http://localhost:8081`. Đăng nhập bằng Google với tài khoản đã được cấp vai trò
Admin/Chuyên gia; backend quyết định quyền, client không tự cấp vai trò.
Supabase Redirect URLs cần có `http://localhost:8081/auth/callback` và callback
HTTPS của Admin production. Giữ đúng hostname/cổng đã cấu hình.

## Tách local và production

- Mỗi client có `development.json` và `production.json` riêng, tạo từ các file
  `.example.json`. Không ghi đè cấu hình hoặc output của môi trường kia.
- Build Admin bằng launcher từ gốc repo:

  ```powershell
  ./scripts/build-admin.ps1 -Target local
  ./scripts/build-admin.ps1 -Target production
  ```

  Output lần lượt là `admin_web/build/web-local` và
  `admin_web/build/web-production`. Build local yêu cầu URL loopback;
  production yêu cầu HTTPS ngoài loopback. Xem bản local đã build bằng
  `backend/.venv/Scripts/python.exe scripts/preview-admin.py`.
- Docker local: `docker compose -f deploy/compose.yaml up --build`, backend bind
  `127.0.0.1:8000`; Compose không tạo database local thay Supabase.
- CI chạy Flutter, backend, database và deployment checks. Sau khi Checks trên
  đúng commit `main` PASS, workflow có thể phát hành backend image; staging CD
  có cờ bật và điều kiện riêng. Merge code không chứng minh production đã cập nhật.

Chi tiết ở [triển khai runtime](docs/runtime-deployment.md),
[CI/CD](docs/continuous-deployment.md) và [Mobile](mobile/README.md).

## Kiểm thử

Sau khi khôi phục assets và cài dependencies, mở terminal đã nạp SDK:

```powershell
Push-Location mobile
flutter analyze
flutter test
Pop-Location

Push-Location admin_web
flutter analyze
flutter test
Pop-Location

npm ci --ignore-scripts --prefix supabase/checks
npm test --prefix supabase/checks

Push-Location backend
.venv/Scripts/python.exe -m ruff check .
.venv/Scripts/python.exe -m ruff format --check .
.venv/Scripts/python.exe -m pytest
Pop-Location
```

Các bài SQL integration dùng PGlite tạm; thiếu dependencies có thể khiến chúng
bị SKIP. Fixture/simulation/CI không chứng minh provider thật, môi trường Cloud
hoặc thiết bị đã chạy thành công. Ghi riêng kết quả kiểm tra thực tế; không đưa
khóa, nội dung chat cá nhân hay dữ liệu người học vào log/fixture công khai.

## Tài liệu

| Nội dung | Hướng dẫn |
| --- | --- |
| Kiến trúc và trạng thái triển khai | [Kiến trúc](docs/architecture.md) · [Trạng thái](docs/implementation-status.md) |
| Giao diện và dependencies | [Warm Editorial](docs/design-system.md) · [Kite UI](docs/admin-kite-integration.md) · [Thư viện](docs/dependencies.md) |
| Câu hỏi và nghiên cứu | [Question Bank API](docs/question-bank-api.md) · [Muse v0.3.2](docs/question-bank-muse-v032.md) · [Thiết kế pilot](docs/pilot-study-design.md) |
| Đánh giá và đo lường | [Assessment API](docs/assessment-api.md) · [Rasch/Grid EAP](docs/psychometric-engine.md) |
| Học tập và trợ lý | [Learning API](docs/learning-api.md) · [Chat/SSE](docs/assistant-live-chat.md) |
| Kết nối AI và vận hành | [Kiểm tra kết nối](docs/ai-connection-check.md) · [Runtime readiness](docs/runtime-readiness.md) · [Worker](docs/worker-operations.md) |

Tài liệu đầu vào được dùng làm đặc tả tham khảo. Tham số IRT, trọng số, ngưỡng và
kết quả mô phỏng/nghiên cứu cần thẩm định trước khi dùng để kết luận năng lực.

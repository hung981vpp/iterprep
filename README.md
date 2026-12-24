# IterPrep

Hệ thống ôn phỏng vấn IT và đánh giá thích ứng theo mục tiêu nghề nghiệp.
Repository hiện ở giai đoạn **khung phát triển**, chưa phải sản phẩm hoàn chỉnh.

## Tên dự án

| Thành phần | Tên |
| --- | --- |
| App | **IterPrep** |
| GitHub Repository | [`iterprep`](https://github.com/hung981vpp/iterprep) |
| Flutter Project | `iterprep` |
| Android Application ID | `click.hwungg.iterprep` |
| iOS Bundle ID | `click.hwungg.iterprep` |
| Supabase Project | `iterprep` |
| Backend Service | `iterprep-api` |
| Web Admin | `iterprep-admin` (Dart package: `iterprep_admin`) |

Đổi tên ngày 09/12/2026; vẫn dùng project Supabase ref `yfckoueypahwxajjhqmb` và
database hiện có. Callback native mới là `click.hwungg.iterprep://login-callback`.
ID app mới được hệ điều hành coi là ứng dụng riêng và cần đăng nhập lại. Khóa cache,
định dạng lưu phiên và namespace sinh ID dữ liệu hiện có được giữ tương thích.

## Cấu trúc

```text
mobile/                 Flutter Android/iOS, có Web để xem trước
admin_web/              Flutter Web quản trị, tách khỏi app người học
backend/                Một dịch vụ FastAPI chia module
supabase/migrations/    Nơi đặt DDL, grants và RLS sau khi thiết kế schema
research/               Mô phỏng và thực nghiệm, tách khỏi dữ liệu người học
deploy/                 Docker Compose local và mẫu Caddy
docs/                   Kiến trúc, phạm vi và trạng thái hiện thực
.github/workflows/      Kiểm tra Flutter và Python
```

Kiến trúc đã chọn: **Supabase Cloud** cho Auth và PostgreSQL/pgvector;
**Cloudflare R2** cho ảnh, avatar, PDF và tài liệu; **FastAPI + Caddy** trên VPS.
Database lưu metadata/object key; backend kiểm tra quyền và cấp URL truy cập file
có thời hạn. R2 hiện mới là lựa chọn kiến trúc, chưa có bucket hoặc adapter kết nối.

## Đã có gì

- Mobile: 5 tab, Auth, tài khoản và mục tiêu qua API; cache cũ được giữ, chuyển sáng/tối.
- Mobile Auth: Google/GitHub qua Supabase, theo dõi phiên, hiển thị tài khoản và đăng xuất.
- Web quản trị: Supabase Auth + quyền DB, quản lý công nghệ/kỹ năng/khung qua Content API.
- Backend: JWT/JWKS, Identity, career và Content authoring, ba login DB riêng/TLS/RLS.
- Khung thư mục cho dữ liệu, thuật toán, AI, nghiên cứu và triển khai.

Auth mobile đã có mã tích hợp; hai provider đã bật, callback và khôi phục phiên sau
hot restart đã qua trên iPhone. Chưa kiểm thử riêng từng provider/logout/cold launch.
Xem [cấu hình Google/GitHub](docs/auth-setup.md). Cloud đã có schema/RLS nghiệp vụ;
chưa có ngân hàng câu hỏi, đánh giá IRT/GACAT hoặc AI/RAG. Hai client có adapter API;
chưa xác minh request bằng token người dùng thật từ thiết bị/Admin Web. Tài khoản
quản trị cần grant DB hợp lệ, không được tự cấp khi đăng nhập.

## Question Bank Research / Muse v0.3.2

Ngân hàng ứng viên chính hiện là Muse v0.3.2, theo lựa chọn của người vận hành; xem
[tiếp nhận và kiểm thử importer](docs/question-bank-muse-v032.md). Gói Codex v0.3 là lịch sử riêng tư.
Đã có mã quản lý ngân hàng câu hỏi và kiểm duyệt trong backend/Admin, importer riêng tư
và mapping nghiên cứu. Migration mới chỉ kiểm thử cục bộ; chưa thay đổi Cloud. Gói dữ liệu
có đáp án nằm ngoài Git, chưa duyệt và không dùng cho assessment chính thức.
Xem [API/importer](docs/question-bank-api.md), [mapping](docs/research-skill-mapping.md),
[pilot](docs/pilot-study-design.md) và [kết quả kiểm thử](docs/implementation-status.md).

## Rasch 1PL / Grid EAP (Phase 4)

Đã có engine số học thuần với posterior immutable theo kỹ năng, golden test tích phân
độc lập và mô phỏng SYNTHETIC có seed/manifest. Cấu hình mặc định chưa được thẩm định;
đã có Assessment Session API INITIAL ở Phase 5, chưa có tham số b cho 72 câu Muse. Xem
[psychometric-engine.md](docs/psychometric-engine.md) và [bàn giao](docs/phase4-handoff.md).
Không có thay đổi Cloud/production từ giai đoạn này.

## Assessment Service (Phase 5)

INITIAL session/readiness/issuance/answers và pause/resume/cancel/finish đã có API,
snapshot bất biến, transaction/receipt/audit và eligibility/boundary gating. Chưa
triển khai runtime Cloud hoặc có ngân hàng đủ điều kiện thật. Xem
[service + diagrams](docs/assessment-service.md) và [API/errors](docs/assessment-api.md).

## Client assets (public R2)

Before any Flutter command after cloning, restore the 50 images at their original paths:

```text
python scripts/assets/inventory.py --check
python scripts/assets/download.py
python scripts/assets/inventory.py --check --verify-local
```

Python 3.12+ and public HTTPS are sufficient; no R2 credentials/backend environment are
needed. Images are ignored and must not be committed, including launcher icons, splash
images and onboarding artwork. Fonts and platform metadata remain in Git. Manifest paths,
SHA-256 and immutable URLs are authoritative. See [local asset setup and contribution
workflow](docs/r2-assets.md) and the [exact 50-image inventory](docs/asset-inventory.md).

CI downloads missing images before Flutter pub get/analyze/tests. If download/checksum
verification fails, stop and check connectivity/source availability; do not regenerate
hashes to accept different content or force-add images. Git history is not rewritten.
The accepted clean rehearsal built Android APK, Mobile Web and Admin Web; iOS native
build remains untested for this migration. The Android MaterialIcons warning is recorded
in the asset guide; this migration does not change UI/fonts.

## Chạy Flutter

Đã chạy debug trên iPhone bằng xcross và Android Emulator Pixel 5/API 33
(BlueStacks 5 đã thử ở bản trước). Mở máy ảo bằng
[launcher emulator](scripts/start-android-emulator.ps1), sau đó dùng
[launcher Android](scripts/debug-android.ps1) với `-DeviceId emulator-5554` từ gốc repo;
xem [SDK/JDK và debug loop](docs/android-debug.md). Giữ phiên debug mở, dùng hot
reload/hot restart cho các lần sửa UI tiếp theo.

Yêu cầu Flutter **3.50.2** / Dart **3.14.2** (bản SDK đang dùng để kiểm tra).
`cupertino_ui` được dùng theo API của SDK này. Nếu `flutter` chưa nằm trong PATH,
thêm `<thu-muc-flutter>/bin` vào PATH của terminal hiện tại.

App người học:

```powershell
cd mobile
flutter pub get
flutter run -d chrome --web-port 8080
```

Web quản trị, trong terminal khác:

```powershell
cd admin_web
flutter pub get
flutter run -d chrome --web-port 8081 --dart-define-from-file=config/development.json
```

Android: chạy `flutter devices`, sau đó `flutter run -d <device-id>` từ `mobile/`.
Build iOS trên máy Windows này dùng bộ xcross portable như phần dưới.
Việc kiểm tra Web không thay cho kiểm thử thiết bị thật.

### iOS với xcross portable trên Windows

Máy hiện có bộ công cụ tại `E:\DATN\xcross`. Dùng launcher để cache, cấu hình và
tệp tạm đi đúng thư mục của bộ portable. Với các lệnh Flutter thông thường, dùng
`E:\DATN\xcross\flutter.cmd` hoặc nạp môi trường bằng:

```powershell
. 'E:\DATN\xcross\portable-env.ps1'
```

Từ gốc repository, kiểm tra và build iOS:

```powershell
cd mobile
& 'E:\DATN\xcross\xcross.cmd' flutter doctor
& 'E:\DATN\xcross\xcross.cmd' flutter build --debug
# Khi cần build release ra IPA:
& 'E:\DATN\xcross\xcross.cmd' flutter build --release --ipa
```

Cú pháp đã được đối chiếu với CLI. Đã chạy doctor, build/ký/cài/chạy debug màn chào mừng
trên iPhone iOS 27, attach debugger và hot reload thành công. Xem [debug iOS](docs/ios-debug.md).
Callback OAuth và khôi phục phiên sau hot restart đã qua; cold launch/logout vẫn cần thử. Không tự chạy
`flutter run`/`xcross flutter run` nếu chỉ cần build, vì lệnh run có thể cài app lên thiết bị.
Luồng Flutter iOS tiêu chuẩn dùng macOS/Xcode vẫn là một lựa chọn khác; xcross là
luồng công cụ riêng của máy Windows này và cần kiểm chứng với các plugin của dự án.

Mobile dùng VPS production theo [hướng dẫn Mobile](mobile/README.md):
`config/production.example.json` → `config/production.json` (ignored), API
`https://api.tracnghiem247.click/v1`. `scripts/debug-android.ps1 -DeviceId emulator-5554`
chọn cấu hình này và app thật; không cần backend local hoặc ADB reverse.
Chọn `-ConfigPath config/development.json` khi cần chạy local rõ ràng.

Các file `config/development.example.json` dành cho cấu hình công khai.
Với mobile, sao chép thành `config/development.json` và điền URL/publishable key:

```powershell
flutter run -d chrome --web-port 8080 --dart-define-from-file=config/development.json
```

Mobile và Admin khởi tạo Supabase Auth khi có cấu hình hợp lệ. Xem
[Admin Web](admin_web/README.md) cho callback 8081, CORS, quyền và các màn đã nối.
Khi nối API trên Android Emulator,
dùng `http://10.0.2.2:8000/v1` thay cho `localhost`; thiết bị thật cần địa chỉ máy chủ
truy cập được. Chỉ URL và publishable key được đưa vào client.

## Chạy backend

Máy Windows này có thể dùng `powershell -ExecutionPolicy Bypass -File scripts/debug-backend.ps1`
từ gốc repo. Launcher kiểm tra kết nối JWKS rồi mở API local với auto reload;
process cần truy cập Supabase Auth và PostgreSQL trên Internet.

Python 3.12 trở lên; môi trường kiểm tra dùng Python 3.13. Từ gốc repository:

```powershell
python -m venv backend/.venv
backend/.venv/Scripts/python.exe -m pip install -e "./backend[dev]"
Copy-Item backend/.env.example backend/.env
cd backend
.venv/Scripts/python.exe -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Chỉ sao chép `.env.example` nếu chưa có `.env`. Các giá trị để trống vẫn cho phép
chạy khung. Mở `http://localhost:8000/docs` hoặc `http://localhost:8000/health`.
`/health` chỉ xác nhận tiến trình API, không xác nhận kết nối cloud hay AI.
Backend có `GET /v1/me` xác minh bearer Supabase rồi đọc profile/status/roles từ DB.
JWT/JWKS không cần secret; Identity DB dùng login riêng và TLS verify-full. Cấu hình
`DATABASE_URL` đã lưu local trong `.env` ignored. Không dùng credential quản trị trong
runtime. Xem [hợp đồng API](docs/backend-api.md) và [database](docs/database.md).

Dependency Python khai báo trong `backend/pyproject.toml`; hiện chưa có lockfile Python.
Hai ứng dụng Flutter có `pubspec.lock` riêng.

## Kiểm tra

Từ mỗi thư mục Flutter (`mobile/`, `admin_web/`):

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

Từ `backend/`:

```powershell
.venv/Scripts/python.exe -m ruff check .
.venv/Scripts/python.exe -m ruff format --check .
.venv/Scripts/python.exe -m pytest
```

## Docker local

```powershell
docker compose -f deploy/compose.yaml up --build
docker compose -f deploy/compose.yaml down
```

Compose chỉ chạy backend trên `127.0.0.1:8000`, dùng Supabase Cloud ở bước tích hợp;
không tạo database local. Mẫu Caddy chưa được bật. Chưa triển khai môi trường thật.

## Tài liệu làm việc

- [Kiến trúc và quy tắc nền tảng](docs/architecture.md)
- [Trạng thái và trình tự triển khai](docs/implementation-status.md)
- [Quy ước giao diện Warm Editorial](docs/design-system.md)
- [Thư viện và quy ước tích hợp](docs/dependencies.md)

Tài liệu đầu vào do người dùng cung cấp được dùng làm đặc tả tham khảo. Các ngưỡng,
trọng số, tham số IRT và kết quả prototype chưa được coi là dữ liệu đã kiểm định.

# Supabase

## Schema đầy đủ

Đã bổ sung toàn bộ nhóm bảng nghiệp vụ theo System Design v1.0. Cloud hiện có
**33 bảng** (1 public + 32 private), RLS trên mọi bảng, pgvector 0.8.2 và 7 role
module NOLOGIN/NOBYPASSRLS. Ba migration `full_business_schema`,
`module_runtime_permissions`, `database_invariants` đã áp dụng thành công.
Verification Cloud: không có FK thiếu index, không lộ helper/private schema cho
client, AI/Learning không được ghi kết quả. Chưa có config/khung/câu hỏi giả.

Migration `20261208101120_optimize_module_policies.sql` đã được người dùng xác nhận
và áp dụng Cloud: context reader backend private và policy không còn chồng lặp.
Smoke rollback Cloud đã qua, gồm Auth trigger, RLS, sửa tên và nhận diện LOCKED.
`20261208102414_identity_backend_access.sql` cấp capability riêng cho login
`tn_identity_api`; login đã provision bằng script, password chỉ nằm trong `.env`
ignored. FastAPI đã nối DB qua pool/TLS verify-full; không dùng tài khoản quản trị.

Chi tiết bảng, quyền, bất biến và giới hạn: [database.md](../docs/database.md).
Toàn bộ migration có **44 test** PGlite + pgvector qua, trong đó 18 test baseline.
Kiểm tra schema đầy đủ bằng `verification/full-schema.sql`. Smoke runtime dùng
`verification/runtime-rollback.sql` (toàn bộ fixture và quyền SET ROLE đều rollback).

Hai migration tiếp theo `20261208103839_career_api_access.sql` và
`20261208113054_content_authoring_api.sql` đã áp dụng. Có ba login API riêng cho
Identity, Learning và Content; password/DSN chỉ lưu trong `.env` ignored. History tám
migration local/remote khớp. Content có revision/approval và bảo vệ taxonomy lịch sử;
`verification/content-rollback.sql` đã qua Cloud rồi rollback toàn bộ. Không cấp
expert/admin cho tài khoản thật hoặc seed công nghệ/kỹ năng/khung. Xem
[Content API](../docs/content-api.md).

## Baseline Identity đã xác minh

`migrations/` chứa SQL DDL, grants và RLS theo thứ tự. Đã chuẩn bị migration đầu
`20261208091409_identity_content_baseline.sql`. Ngày 08/12/2026 người dùng đã chạy
SQL Editor và báo `Success. No rows returned`. Probe Cloud xác nhận bảng profiles
chặn đọc ẩn danh (`42501: permission denied`). Người dùng đã gửi kết quả
`verification/baseline.sql`: đủ 4 bảng bật RLS, 5 vị trí đang active, hai bộ đếm
thiếu profile/learner grant bằng 0 và cả 5 cờ quyền cần chặn đều false.
Sau đó agent đã link CLI 2.109.1 tới đúng project và chạy verification trực tiếp
trên Cloud với kết quả khớp. Hai function/trigger khớp nguồn, security mode và
search_path của migration local. History đã ghi nhận `20261208091409`; list local/
remote khớp và dry-run push báo database up to date. FastAPI Identity đã nối DB runtime.

| Bảng | Trách nhiệm | Client |
| --- | --- | --- |
| `public.profiles` | Hồ sơ ứng dụng, trạng thái ACTIVE/LOCKED; ID tham chiếu Auth | Chỉ SELECT hồ sơ ACTIVE của chính mình |
| `app_private.user_roles` | Quyền learner/expert/admin do máy chủ quản lý | Không truy cập |
| `app_private.career_roles` | 5 vị trí đã thống nhất | Chờ API danh mục |
| `app_private.skills` | Danh mục kỹ năng, chưa seed | Chờ rà soát khung năng lực |

Thiết kế theo System Design v1.0, mục 6.1 và 8.2. Không tạo toàn bộ bảng dự kiến
ngay: framework có phiên bản, mục tiêu, câu hỏi và kết quả được thêm khi triển khai
module tương ứng. Không chuyển kỹ năng preview hoặc tự chọn ngưỡng/trọng số thành
khung đánh giá được công bố.

Migration tạo trigger Auth → profile + quyền learner, không lấy quyền/trạng thái
từ metadata. Có backfill người dùng Google/GitHub đã đăng nhập trước đây. Function
trigger nằm trong schema private, `search_path` rỗng và thu hồi EXECUTE client.
`app_private` bật RLS và thu hồi quyền của PUBLIC/anon/authenticated/service_role;
Các migration sau đã cấp capability role module; baseline này tự nó không cấp
quyền runtime database cho backend. Không thêm schema này vào Data API.
API `/v1/me` hiện đọc profile/status/grants từ PostgreSQL mỗi request, từ chối
account LOCKED. Email/avatar chỉ hiển thị từ phiên Auth; metadata không cấp quyền.

## Đưa lên project Cloud

Repo đã có `config.toml` cho CLI/local; chỉ expose `public` và `graphql_public`,
không expose `app_private`. Không có seed file riêng nên local seed đã tắt.
Cấu hình này chưa được push lên Cloud, không thay URL callback/Auth của app.

Trên Windows hiện tại, npm shim `supabase.cmd` không tìm được binary đã cài.
Dùng launcher trong repo để gọi native CLI 2.109.1 sẵn có trên ổ E:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 --version
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 login --no-browser --output-format text --agent no
```

`--output-format text --agent no` cần cho luồng login tương tác; nếu để auto-detect
JSON mode, CLI từ chối hỏi verification code. Launcher chỉ đặt working directory
và tắt telemetry cho tiến trình, không in/lưu token trong repository.
Đã hoàn tất đăng nhập bằng verification code và link project `yfckoueypahwxajjhqmb`
(`tracnghiem247`). Credential do CLI quản lý ngoài repo, không dùng trong FastAPI/Flutter.

Các lệnh kiểm tra từ gốc repo:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 db query --linked --file supabase/verification/baseline.sql
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 migration list --linked
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 db push --linked --dry-run
```

Session pooler đã đọc từ metadata CLI: `aws-1-ap-southeast-1.pooler.supabase.com`,
port `5432`, database `postgres`, PostgreSQL `17.12.0.002` (Singapore).
Credential Identity runtime đã provision riêng; không dùng metadata/CLI token như
password runtime. Xem [backend API](../docs/backend-api.md).

URL/publishable key không có quyền chạy DDL. Cần phiên quản trị Supabase hoặc
kết nối PostgreSQL của project; không gửi password/access token vào chat.

Ưu tiên áp dụng migration bằng Supabase CLI đã xác thực, từ gốc repo:

```powershell
supabase link --project-ref yfckoueypahwxajjhqmb
supabase db push --linked --dry-run
supabase db push --linked
```

Chỉ push sau khi kiểm tra đúng project và danh sách migration. Cú pháp đã đối
chiếu help CLI 2.109.1. CLI đã init/link; chỉ chạy dry-run push, không áp dụng lại DDL
baseline. Giữ `app_private` ngoài danh sách exposed schemas. Các lệnh `supabase ...`
có thể gọi qua launcher ở trên trên máy này.

Cách thủ công khi chưa nối CLI: mở [SQL Editor của project](https://supabase.com/dashboard/project/yfckoueypahwxajjhqmb/sql/new),
chạy toàn bộ file migration một lần bằng role quản trị. File có transaction;
không chạy từng đoạn hoặc chạy lại sau khi đã thành công. Sau đó chạy
`verification/baseline.sql` để kiểm tra cấu trúc, RLS/grants và backfill.
Kiểm tra đăng nhập Google/GitHub mới và đọc hồ sơ thật sau khi áp dụng vì trigger
Auth có thể làm signup thất bại nếu không tương thích môi trường hosted.

SQL Editor không tự ghi migration history của CLI. Khi nối CLI về sau, chỉ sau khi
xác nhận đúng migration đã áp dụng đầy đủ mới đồng bộ lịch sử:

```powershell
supabase migration repair --linked --status applied 20261208091409
```

Không dùng repair để che lỗi hoặc đánh dấu migration chưa chạy.

## Kiểm tra cục bộ

```powershell
npm ci --prefix supabase/checks --ignore-scripts
npm test --prefix supabase/checks
```

18 test baseline thực thi SQL bằng PGlite/PostgreSQL: backfill, trigger, chỉ cấp learner,
RLS đọc chính mình, hồ sơ bị khóa, cấm client ghi/TRUNCATE, chặn private schema,
FK và constraint. Dependency test 0.6.2 được khóa trong package-lock; không dùng
PGlite cho runtime FastAPI/VPS. Auth là stub tối thiểu của test; chưa xác minh
luồng OAuth signup trên thiết bị sau migration. Smoke rollback Cloud đã thử INSERT
Auth user, bootstrap learner, sửa tên qua backend role và profile LOCKED. Probe
Data API Cloud đã xác nhận chặn đọc hồ
sơ ẩn danh; verification quản trị chạy trực tiếp qua CLI xác nhận cấu
trúc, cờ RLS/grants và backfill. Hành vi gọi FastAPI bằng access token thật từ
mobile vẫn cần kiểm tra khi nối Flutter với API.
Docker local hiện chưa hoạt động nên chưa chạy full Supabase stack.

Security advisors Cloud qua CLI không báo lỗi bảng/RLS/function; còn một WARN
`auth_leaked_password_protection` (bảo vệ mật khẩu rò rỉ chưa bật). Chưa thay đổi
thiết lập này; ứng dụng hiện chọn Google/GitHub, không triển khai đăng nhập mật khẩu.

Khi triển khai tiếp: tách dữ liệu nhạy cảm, kiểm tra RLS/quyền kỹ thuật và bảo vệ đáp án,
phiên bản cùng kết quả trước khi nối client. Dữ liệu seed phải phân biệt fixture và dữ liệu thật.

## Danh mục onboarding — 10/12/2026

Đã nạp 10 công nghệ, 42 kỹ năng và 20 khung DRAFT theo yêu cầu người quản trị.
Dữ liệu ở [catalog/onboarding-v1.json](catalog/onboarding-v1.json); dùng script
[seed_onboarding_catalog.py](../scripts/seed_onboarding_catalog.py) với Content login
giới hạn, mặc định rollback preview, --apply mới commit. Đây không phải SQL seed
tự chạy khi db reset, không thay cấu hình CLI hoặc lịch sử migration.

Nháp chưa có trọng số/ngưỡng hoặc phê duyệt nên chưa hiện trong bước công nghệ
của mobile. [Hướng dẫn hoàn thiện và công bố](../docs/onboarding-catalog.md).

# M1 — Auth thật và lưu mục tiêu trên Pixel

Ngày 17/12/2026. Branch `codex/m1-auth-goal`, nền main `457602f`.
Trạng thái chức năng PASS. Source HEAD `8b4688698d91552b7aca593e2b92e2306d7a530e`
đã đạt Checks 16/16 SUCCESS. Mọi commit tài liệu sau đó được kiểm tra bằng run
riêng trên exact HEAD tại PR #35. Đây là nghiệm thu phát triển của M1.

## Thao tác và bằng chứng

Người dùng thao tác trên `IterPrep_Pixel5_API33` (`emulator-5554`), đăng nhập
Google thật qua Supabase Auth hiện có. Chọn Backend Developer → Intern →
Python (DEV ONLY), lưu và mở Cá nhân → Tài khoản. Người dùng xác nhận đã lưu,
xem được hồ sơ và vẫn đúng mục tiêu sau khi đóng app khỏi đa nhiệm rồi mở lại.
Công cụ UI bị chặn do nhận nhầm emulator là Codex; không có ảnh do agent chụp.
Xác nhận UI của người thao tác được đối chiếu với PID và request trực tiếp:

| Bằng chứng, UTC | Kết quả |
| --- | --- |
| 13:26:56 GET /v1/catalog/roles | 200 |
| 13:27:05 GET /v1/catalog/frameworks | 200 |
| 13:27:08 POST /v1/goals, GET /v1/goals | 200 / 200 |
| 13:27:15 GET /v1/me | 200 |
| Cold reopen: Android PID 6402 → 6682 | Tiến trình app thay đổi |
| 13:28:10 GET /v1/goals; 13:28:17 GET /v1/me | 200 / 200 sau mở lại |
| Subject các request | Cùng hash `93c53cc34ee5…`, không ghi token/body |
| Đọc lại DB qua tn_identity_api → tn_identity | Hồ sơ ACTIVE, khớp subject Auth |
| Đọc lại qua tn_learning_api → tn_learning | Một goal hiện hành, INTERN / backend_developer / Python (DEV ONLY), khớp subject |
| Hai kết nối module khi đọc lại | TLS, verify-full và guard quyền login còn nguyên |

Bằng chứng ignored trên máy: `tmp/m1-development/requests.jsonl` và
`acceptance.json`. File private/verified-subject.json và private/runtime.json
không được chia sẻ/commit; Git không chứa email, token hay mật khẩu thử.

## Sửa lỗi và cấu hình

- ModuleDatabase nhận CA riêng qua DSN server-side, vẫn ép verify-full và giữ
  CA Supabase mặc định. CA thiếu/lặp bị từ chối, guard hạn quyền giữ nguyên.
- `scripts/dev/m1_runtime.py`: PostgreSQL loopback riêng, migration gốc, catalog
  DEV ONLY. Ba login runtime riêng, không superuser/BYPASSRLS/INHERIT.
- Tool chỉ đọc init settings đã kiểm tra, không kế thừa DSN hoặc provider key
  từ environment/.env của terminal; không bật module ngoài M1.
- Hai request đầu trả 403 vì DB mới chưa có hồ sơ. Lệnh seed-user mirror subject
  đã được Auth thật xác minh vào auth.users local; trigger gốc tạo learner.
- Android debug launcher gọi SDK trực tiếp sau portable-env, tránh flutter.cmd
  chuyển cwd worktree ổ C sang ổ E.
- APK build PASS khi tắt incremental Kotlin riêng lần build local; đã phục hồi
  Gradle properties. Không đổi dependency/lockfile.
- Pixel boot bằng loader cô lập; không đổi nội dung binary SDK hay xóa AVD.

## Chạy lại trên máy phát triển

Backend Python dùng venv/lock hiện có, Flutter portable 3.50.2. Public config
ignored `mobile/config/development.json`: API_BASE_URL=http://localhost:8017/v1.
Không copy DSN Cloud. Container `iterprep-m1-pg`, volume `iterprep-m1-data`,
chỉ publish 127.0.0.1:55441. Init dùng image local đã có
`iterprep-gate-i-pg17:synthetic-20261217` và ICU/timezone tại
`E:/DATN/InterPrep/tmp/pr34-pg17-rootfs/usr/share/`; không tự pull image.
Tool từ chối init khi đã có config để giữ dữ liệu. Cert dev hết hạn sau 7 ngày.

```powershell
# Chỉ lần đầu, checkout cô lập mới với image/rootfs local đã chuẩn bị:
python scripts/dev/m1_runtime.py init
# Lần sau, giữ nguyên volume và config:
docker start iterprep-m1-pg
python scripts/dev/m1_runtime.py serve
# Terminal khác, Pixel đã boot và app đã cài:
./scripts/debug-android.ps1 -DeviceId emulator-5554 -Attach
# Chỉ sau request từ tài khoản thử đã được Auth thật xác minh:
python scripts/dev/m1_runtime.py seed-user
```

Pixel đang dùng loader cô lập
`E:/DATN/InterPrep/tmp/pixel-m1-sdk/emulator/emulator.exe`, tham số
`-avd IterPrep_Pixel5_API33 -gpu auto -no-boot-anim`, portable-env đã nạp,
ANDROID_AVD_HOME=E:/DATN/android-avd, ANDROID_USER_HOME dưới profile portable.
Không xóa AVD/data để sửa launcher. Sau cold reopen đã gắn lại Flutter debug.

## Regression và ranh giới

- Backend unit/security: 503 PASS; thêm 10 guard M1 PASS.
- Career/Learning integration: 31 PASS trên PGlite fixture.
- Database checks: 76 PASS trên PGlite fixture.
- Mobile analyze: PASS; mobile tests: 606 PASS; APK debug: PASS.
- Ruff: PASS. [Checks source HEAD 8b46886](https://github.com/hung981vpp/iterprep/actions/runs/50065707691): 16/16 SUCCESS, gồm native PostgreSQL, full backend inventory, database/RLS, Mobile/Admin, offline transport/research, assets, deployment fixtures và image smoke.
- Full source CI: **1328 backend PASS**, gồm **128 native PostgreSQL**; **76 database/RLS PASS**, **606 Mobile PASS**, **108 Admin PASS**. Các shard được gate backend đối soát đầy đủ, không lặp test.
- Theo dõi [PR #35](https://github.com/hung981vpp/iterprep/pull/35) cho CI exact HEAD mới nhất. Bản cập nhật tài liệu không đổi code đã được nghiệm thu trên Pixel.

Hai test backend ban đầu thiếu dependency PGlite trong checkout mới; sau
npm ci --ignore-scripts, 503 test đều PASS. Fixture không thay bằng chứng Pixel.
Assessment/AI/live bank nằm ngoài M1. Khi mở đánh giá, endpoint assessment trả
503 vì module chưa cấu hình; không nới guard hay dựng kết quả giả để che lỗi.
Catalog DEV ONLY chỉ thử chọn/lưu goal, không công bố lên Cloud. Các gate
migration/Cloud/phát hành trước đó vẫn độc lập. Không merge, deploy hay SQL Cloud.


## P2 — Cô lập ngay từ đường startup

Review tại HEAD `0cd816b` phát hiện import `app.main` dựng app mặc định trước
khi M1 áp dụng settings riêng. Environment hoặc .env không hợp lệ có thể khiến
serve thất bại ngay ở import.

Thân `create_app` được chuyển nguyên vẹn sang `app.factory`. M1 import factory
này trực tiếp. `app.main` tiếp tục re-export `create_app` và dựng `app` mặc định
cho entry point ASGI hiện có. Việc tạo settings mặc định vẫn thuộc caller cần
nó; import factory không tự tạo ứng dụng hoặc đọc get_settings.

Ba regression dùng process Python mới với environment sai, .env sai và cả hai.
Chúng gọi `serve`, dựng app thật, chạy lifespan qua TestClient và kiểm tra health,
401 chưa xác thực, ba repository M1, các module/provider ngoài M1 đều tắt và
`app.main` chưa được import. Chỉ bước bind Uvicorn được thay bằng hook kiểm tra;
network guard giữ các kết nối database/provider bên ngoài test bị chặn. Windows
asyncio vẫn được phép tạo socketpair loopback nội bộ.

Trước sửa, cả 3 case thất bại tại `app.main → create_app → get_settings`. Sau sửa,
**111/111 targeted tests PASS**, gồm startup, settings, Auth, TLS, health và worker
CLI regression. Ruff check/format PASS. Full required Checks cho bản sửa lấy theo
exact HEAD/run mới nhất tại PR #35.

Startup local được kiểm tra riêng bằng process Uvicorn thật tại port8017, cwd có
.env sai và environment sai. Health trả200, đọc hồ sơ ACTIVE và một goal hiện hành
qua hai login restricted/TLS thành công. Hash hai file evidence M1 gốc giữ nguyên.
Evidence mới ở `tmp/m1-development/p2-startup/result.json` và
`tmp/m1-p2-{before-fix,targeted}.log`; không lưu token hoặc mật khẩu vào báo cáo.

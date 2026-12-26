# IterPrep Mobile

Ứng dụng người học dùng Flutter Cupertino, Riverpod, GoRouter, Warm Editorial /
Liquid Glass và Google Sans đóng gói offline. Các màn Auth, mục tiêu, Assessment, hồ sơ năng lực,
Learning/AI Agent, Practice, Reassessment và History đã có authenticated API clients.
Backend production hiện tại: **https://api.tracnghiem247.click/v1**.

## Chạy app thật với VPS production

1. Sao chép `config/production.example.json` thành `config/production.json`.
2. Điền đúng Supabase **publishable** key và các public Google client IDs đã đăng ký.
   Giữ project Auth phù hợp với backend. File thật được Git ignore.
3. Trên Windows hiện tại, từ repository root:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -DeviceId emulator-5554
   ```

Launcher chọn `config/production.json`, entrypoint `lib/main.dart` và route `/start`.
Nó không fallback sang cấu hình local khi file thiếu, không override repository/provider
bằng fake và không tạo `adb reverse` cho API HTTPS. Giữ terminal để hot reload (`r`)
hoặc hot restart (`R`); không rebuild/reinstall cho mỗi chỉnh sửa UI.

Dùng Flutter trực tiếp từ `mobile/` khi môi trường SDK đã sẵn sàng:

```powershell
flutter run --debug -d emulator-5554 --target=lib/main.dart --dart-define-from-file=config/production.json
```

Đổi dart-defines/entrypoint cần build mới. Update bằng cùng app ID và signing key,
không uninstall/clear data: giữ Auth storage, theme và các journal/idempotency hiện có.
Không dùng `test/dev/learning_loop_app.dart` hoặc config synthetic cho production.
Bản debug trên Pixel không phải bản phát hành Play Store; release signing vẫn cần
key phát hành riêng trước khi phân phối chính thức.

## Cấu hình và giới hạn

Client chỉ nhận API URL, Supabase URL/publishable key và public OAuth client IDs.
Không thêm DSN database, mật khẩu, service-role, khóa OpenAI/9router/Cloudflare/R2
vào Dart, assets, logs hoặc dart-defines. Auth dùng Google native / GitHub PKCE,
callback `click.hwungg.iterprep://login-callback`; backend xác minh JWT và quyền.

Mọi feature dùng chung authenticated `ApiClient` đến URL được chọn; app không tự
khởi động backend local hoặc gọi provider AI. Backend VPS chỉ có module nào được
cấu hình thì module đó phục vụ được. Missing framework/candidate pool/measurement
policy/AI readiness phải giữ trạng thái thật từ server, không sinh score, goal,
plan, câu hỏi hoặc progress giả. Practice không thay năng lực assessment.

Muốn dùng database phát triển cô lập hoặc fixture thì chọn rõ ràng:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -DeviceId emulator-5554 -ConfigPath config/development.json
```

File development và evidence M1/M2/M3 được giữ nguyên. Endpoint loopback explicit
được launcher forward bằng ADB; không forward production về máy local.

## Cấu trúc và kiểm thử

`lib/app/` ghép bootstrap/routes; `core/` gồm config/storage/theme/network;
`features/` chia domain/data/presentation; provider composition giữ ngoài widget.
Onboarding giữ ba thanh tiến trình, bỏ dòng “Mục tiêu học tập” và bộ đếm số bước.
Khi đổi bước, option pages trượt ngang; chỉ chữ mờ dần và đi xuống khi ẩn, chữ mới
hiện dần từ dưới lên. Ảnh minh họa và footer Trước/Tiếp tục đứng yên; giảm chuyển
động và kiểm tra điều kiện lưu giữ nguyên.

Cache keys và journal revision-CAS/operation IDs không đổi khi chọn production.
Xem [kiến trúc](../docs/architecture.md) và [debug Android](../docs/android-debug.md).

```powershell
flutter analyze
flutter test
dart format --output=none --set-exit-if-changed lib test
```

DTO generated files nằm cạnh source; chạy `dart run build_runner build` khi thay
annotation. [iOS debug](../docs/ios-debug.md) có launcher xcross riêng; Android PASS
không chứng minh iOS production. Test fixture chỉ chứng minh regression phần mềm,
không phải kết quả đo hoặc chất lượng AI thật.

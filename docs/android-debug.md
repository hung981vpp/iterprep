# Debug Android trên BlueStacks 5

IterPrep dùng Application ID mới `click.hwungg.iterprep` và callback
`click.hwungg.iterprep://login-callback` từ 09/12/2026. Các bằng chứng cài/chạy
bên dưới thuộc ID cũ tại thời điểm kiểm tra; chưa xác minh Android với ID mới.

BlueStacks hiện dùng instance Pie64, Android 9/API 28, `android-x64`, ADB local
`127.0.0.1:5555`. ADB có thể hiện thêm `emulator-5554` cho cùng instance; chọn rõ
`127.0.0.1:5555` khi debug để không chọn nhầm thiết bị.

Bộ công cụ portable trên máy này:

- Flutter: `E:\DATN\xcross\flutter.cmd`.
- Android SDK: `E:\DATN\android-sdk`.
- JDK Temurin 21: `E:\DATN\android-tools\jdk-21.0.13.1+2`.
- Cache Gradle: `E:\DATN\xcross\data\gradle`; Android user data/debug key:
  `E:\DATN\xcross\data\profile\.android`.
- Project dùng compile SDK 36, build-tools 36.0.0, NDK 28.2.13676358,
  AGP 9.3.1 và Gradle 9.5.0.
  Gradle đã bổ sung API 35 và CMake 3.22.1 cho các dependency, cũng trong SDK ổ E.

Từ repository root, khởi chạy debug:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1
```

Giữ terminal này mở, dùng `r` để hot reload và `R` để hot restart. Không chạy lại
build/install cho mỗi thay đổi UI. Nếu terminal đã detach nhưng app debug còn chạy,
thử attach thay vì cài lại:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -Attach
```

Script chỉ cấu hình SDK/JDK trong process hiện tại; không sửa JAVA_HOME/PATH toàn máy.
Nếu vị trí bộ công cụ thay đổi, truyền `-AndroidSdk`, `-JavaRoot`, `-DeviceId` tương ứng.
`-SoftwareRendering` dùng khi cần chẩn đoán renderer của máy ảo, không bật mặc định.

Supabase dùng file local `mobile/config/development.json` được Git bỏ qua. Callback
OAuth Android vẫn là `vn.tracnghiem247.app://login-callback`, cùng allowlist đã dùng
trên iPhone. Xem `auth-setup.md`.

Thiết lập Android lần đầu cần tải SDK/JDK và cache Gradle/engine. Từ các lần sau,
ưu tiên giữ phiên debug/attach. Chạy trên BlueStacks không thay thế kiểm thử Android
vật lý hoặc iOS.

## Kết quả ngày 08/12/2026

- Đã kết nối đúng BlueStacks qua `127.0.0.1:5555`, cài và mở app debug
  `site.tracnghiem247.tracnghiem247` ở foreground.
- APK debug tại `mobile/build/app/outputs/flutter-apk/app-debug.apk` (khoảng 87.7 MiB).
- Đã xem màn chào mừng với minh họa IT trong phòng, hai nút Google/GitHub, không thấy
  lỗi bố cục trong ảnh chụp `tmp/bluestacks-welcome.png` (ignored).
- Dart VM Service đã kết nối. Thử `r`: hot reload hoàn tất trong 313 ms.
- ADB daemon đang dùng `E:\DATN\android-sdk\platform-tools\adb.exe`; SDK/JDK,
  Gradle cache và Android user data của phiên debug đều đặt trong `E:\DATN`.
  ADB trong Downloads ổ C là công cụ có sẵn từ trước, không phải gói mới tải.
- Chưa kiểm thử đăng nhập OAuth/lưu phiên trên Android hoặc thiết bị Android vật lý.

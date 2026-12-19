# Debug Android

## Android Emulator / Android Studio

Android Studio đang cài tại `E:\AndroidStudio`. SDK dùng chung vẫn là
`E:\DATN\android-sdk`; không cần tải lại SDK từ IDE. Android Emulator 37.3.10
đã kiểm tra `-accel-check`: WHPX hoạt động. Máy `IterPrep_Pixel5_API33` dùng
Pixel 5, Android 13/API 33 Google Play x86_64, 4 CPU, 4096 MB RAM. System image
nằm trong SDK; dữ liệu AVD tại `E:\DATN\android-avd`, Android user data tại
`E:\DATN\xcross\data\profile\.android`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start-android-emulator.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -DeviceId emulator-5554 -Route /onboarding
```

Giữ hai terminal; dùng `r`/`R` ở terminal Flutter khi sửa UI. `ANDROID_AVD_HOME`
được cấu hình trong process của launcher, không đổi PATH hoặc biến môi trường
Windows toàn máy. Lần boot đầu khoảng 46 giây, `sys.boot_completed=1`, ADB nhận
`emulator-5554`; đã thấy package Google Play và Google Play services. Đây là
xác minh máy ảo; chưa tự chứng minh đăng nhập hoạt động.

Đã build/cài/chạy `click.hwungg.iterprep` ở `/onboarding` trên máy này. ADB xác
nhận MainActivity foreground; đã xem screenshot thật của màn chọn vị trí và
cấp độ. Đã chụp giữa chuyển cảnh cả Tiếp/Trước: nội dung trượt đúng chiều,
footer đứng yên. Artifact ignored: `tmp/iterprep-android.png`,
`tmp/iterprep-slide-forward-mid.png`, `tmp/iterprep-slide-back-mid.png`.
Hot reload hoàn tất trong 402 ms; giữ terminal Flutter/emulator mở.
Người dùng đã hoàn tất Google native và xác nhận vào màn chọn vị trí/trang chủ.
Backend debug đã chạy, nối qua `adb reverse tcp:8000 tcp:8000`.
Chưa thử GitHub, logout/cold launch hoặc lưu mục tiêu trên máy ảo này;
chuyển cảnh trong debug không thay thế đo hiệu năng profile/release.

Khi attach lại, launcher giữ `--dart-define-from-file` để hot restart vẫn có
cấu hình Supabase/Google. Nếu logcat còn URL VM của process cũ, lấy URL mới từ
log của PID app hiện tại rồi truyền `-Attach -DebugUrl <device-vm-url>`.
URL này dùng cổng phía Android (Flutter tự forward), không dùng cổng localhost
đã forward thủ công. Native Google Android chỉ đổi Dart; plugin đã có trong APK,
nên dùng attach/hot restart thay vì rebuild cho thay đổi này.

Tham khảo tăng tốc Windows chính thức:
https://developer.android.com/studio/run/emulator-acceleration

## Genymotion

Genymotion tại `E:\Genymotion` được cấu hình dùng **custom Android SDK tools**
với SDK `E:\DATN\android-sdk`. Ảnh chụp lưu trong
`E:\DATN\TracNghiem247\tmp\genymotion` (ignored).
Sau khi tải và khởi động máy ảo, kiểm tra `adb devices -l` rồi chạy launcher
với đúng device ID và route cần sửa:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -DeviceId <device-id> -Route /onboarding
```

Launcher mặc định vẫn mở `/login`; giữ phiên debug và dùng `r`/`R` khi sửa UI.
Chưa xác minh build/chạy Genymotion cho tới khi máy ảo được ADB nhận và attach.

Ngày 09/12/2026, Pixel 5a Android 15/x86_64 đã được ADB nhận tại
`192.168.56.101:5555`, nhưng `sys.boot_completed` trống, bootanimation còn chạy,
chưa có `system_server`/dịch vụ power. VirtualBox dùng NEM trên máy có Hyper-V;
cấu hình VM là 8 CPU/6144 MB. Đã dừng VM qua gmtool. Genymotion ghi nhận lỗi
Android 15/16 trên Windows và khuyên Android 14 trở xuống:
https://support.genymotion.com/hc/en-us/articles/4413256653969-The-virtual-device-crashes-freezes-or-fails-to-boot-on-Windows
Chưa tạo máy thay thế hoặc chạy app: lệnh liệt kê image/tạo VM qua gmtool yêu cầu
license; công cụ điều khiển cửa sổ không kết nối được native pipe.

## BlueStacks 5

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
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -DeviceId emulator-5554
```

Giữ terminal này mở, dùng `r` để hot reload và `R` để hot restart. Không chạy lại
build/install cho mỗi thay đổi UI. Nếu terminal đã detach nhưng app debug còn chạy,
thử attach thay vì cài lại:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/debug-android.ps1 -Attach
```

Script chỉ cấu hình SDK/JDK trong process hiện tại; không sửa JAVA_HOME/PATH toàn máy.
Nếu worktree và Android SDK ở hai ổ khác nhau, launcher tắt Kotlin incremental và
chọn compiler in-process qua GRADLE_OPTS của riêng process để tránh cache C:/E:.
Không thay Gradle global hoặc SDK; không dừng daemon của worktree khác.
Nếu vị trí bộ công cụ thay đổi, truyền `-AndroidSdk`, `-JavaRoot`, `-DeviceId` tương ứng.
`-SoftwareRendering` dùng khi cần chẩn đoán renderer của máy ảo, không bật mặc định.

Launcher hiện mặc định `mobile/config/production.json` (Git ignored), API thật
`https://api.tracnghiem247.click/v1`, entrypoint `lib/main.dart`, route `/start`.
Tạo file từ `mobile/config/production.example.json`, chỉ dùng public client config.
Không khởi động backend local/ADB reverse khi API dùng HTTPS production. Chọn rõ
`-ConfigPath config/development.json` để quay lại môi trường phát triển; không có
fallback ngầm. Không dùng entrypoint fixture để thay dữ liệu production.

Callback OAuth Android là `click.hwungg.iterprep://login-callback`; xem
[Auth setup](auth-setup.md). Không đổi app ID, namespace Auth hoặc journal; update
APK cùng signing key và giữ dữ liệu app. Full luồng production chỉ được ghi PASS
khi thao tác bằng tài khoản thật; thiếu framework/bank/provider trả readiness thật.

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

## Danh mục vị trí thật — 10/12/2026

Repository hiện ở `E:\DATN\InterPrep`. Backend đã mở lại từ thư mục mới;
Android nhận danh sách từ `GET /v1/catalog/roles` (200), đúng `career_roles`.
Launcher `debug-android.ps1` tự `adb reverse` cổng của `API_BASE_URL` khi host
là localhost/loopback; URL API từ xa không bị thay đổi. Backend vẫn chạy ở
terminal riêng. Không cần rebuild APK cho thay đổi catalog Dart này.

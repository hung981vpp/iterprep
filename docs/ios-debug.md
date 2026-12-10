# Debug iPhone với xcross portable

## Onboarding và font Be Vietnam Pro — 09/12/2026

Màn `/onboarding` có ba bước chọn vị trí/cấp độ/công nghệ, Liquid Glass mỏng,
không logo hoặc Để sau. Header, minh họa và CTA cố định, chỉ danh sách lựa chọn
cuộn. 54 test mobile qua; có test cuộn giữ nguyên tọa độ header/CTA và màn
ngang/chữ lớn/sáng/tối. Toàn bộ mobile/Admin chỉ dùng Be Vietnam Pro, đã bỏ
đăng ký và asset Lora. FontManifest trong app bundle mới chỉ còn BeVietnamPro
và bộ icon Cupertino.

Đã mở lại debug qua `scripts/debug-ios.ps1 -Route /onboarding`, cài/ký/attach
thành công, VM Service và hot reload sẵn sàng. Route debug không sửa quyết định
điều hướng production `/login` → đọc mục tiêu → `/home` hoặc `/onboarding`.
Ảnh render local tại `tmp/onboarding-role-light.png` và `tmp/onboarding-role-dark.png`
(ignored). Chưa xác minh thao tác lưu mục tiêu từ iPhone vào Cloud với khung thật.

Khi VM Service đã ngắt, xcross 2.1.3 có thể báo `Reloaded 0.0s` dù iPhone vẫn
chạy mã cũ; cần kiểm tra source qua VM Service thay vì chỉ dựa vào dòng trạng thái.
Lần phục hồi nút Trước/Tiếp đã phải chạy lại debug vì `R` báo `VM Service: not
connected`. Khi chạy launcher qua công cụ terminal, bật PTY (`tty: true`) để giữ
stdin tương tác; dùng pipe có thể báo lỗi raw mode và tự kết thúc phiên sau attach.

## Đổi tên IterPrep ngày 09/12/2026

Flutter package mới `iterprep`, app hiển thị **IterPrep**, Bundle ID mới
`click.hwungg.iterprep`. Callback `click.hwungg.iterprep://login-callback` đã được
thêm vào Supabase Cloud; ref/URL/database hiện có giữ nguyên. Người dùng gửi lại
cùng Google iOS Client ID cho Bundle ID mới. Các kết quả và artifact bên dưới
được ghi theo tên/ID tại thời điểm kiểm tra; không tự chứng minh app ID mới đã chạy.
Đổi tên package/Bundle ID cần một lượt cài debug mới; sau đó giữ phiên cho `r`/`R`.

Đã build/ký/cài `mobile/build/xcross-ios/iterprep.app` và đọc metadata thực tế từ
iPhone: `CFBundleIdentifier=click.hwungg.iterprep`, tên hiển thị **IterPrep**.
Ảnh `tmp/iphone-iterprep-status.png` (ignored) có trang chủ với thương hiệu mới.
Người dùng đã hoàn tất Google trên app ID mới và xác nhận vào trang chủ. Kết nối
hot reload ban đầu ngắt trong lúc thao tác xóa app cũ; đã mở lại phiên debug để
khôi phục kết nối. Không thay dữ liệu Supabase hoặc khóa lưu phiên.

Phiên debug mới đã kết nối VM Service và báo **Hot reload ready**. Khi cài lại
bị chờ vì tiến trình IterPrep cũ còn chạy, đã lấy PID theo đúng bundle ID mới và
gửi SIGTERM cho riêng tiến trình đó; bước cài hoàn tất, debugger attach lại.

## Kiểm tra release AOT

Ngày 2026-12-08 đã build thành công bản release với thanh tab Liquid Glass:
`mobile/build/xcross-ios/tracnghiem247.app` (ignored). Binary
`Frameworks/App.framework/App` là Mach-O ARM64, 7.348.144 byte, không có
`kernel_blob.bin`. Đã ký, cài và mở trên iPhone iOS 27 qua USB sau khi người dùng
khôi phục kết nối Apple Mobile Device. Screenshot
`tmp/iphone-glass-tabs-release.png` cho thấy màn Cá nhân, phiên đăng nhập còn
và thanh tab kính hiển thị đầy đủ. Sau khi phiên xcross kết thúc, DVT vẫn thấy
tiến trình app đang chạy độc lập. Người dùng thử cuộn, chuyển tab và mở lại từ
icon, xác nhận “Mượt, ổn rồi”. Đây là đánh giá sử dụng thực tế; chưa đo
FPS/raster/GPU.

xcross 2.1.3 gọi `const_finder.dart.snapshot`, nhưng artifact của Flutter 3.50.2
đã bỏ file này. Lần build thử dùng source chính thức tag v2.1.3 trong `tmp/`,
truyền `treeShakeIcons: false` ở `FlutterRunCommand`; không thay SDK đã cài.
Đây vẫn là release AOT, chỉ giữ nguyên font icon. CLI `flutter build` có cờ
`--no-tree-shake-icons`, còn `flutter run` phiên bản này chưa có cờ tương ứng.
Khi source CLI xuất cảnh báo Swift trên stderr, đặt `$ErrorActionPreference =
'Continue'` sau khi nạp portable-env để PowerShell không dừng nhầm tiến trình.

Log local: `tmp/xcross-release-glass-tabs.log`,
`tmp/xcross-release-install-glass-tabs.log` (ignored). Cài bằng chính app bundle
đã build để không biên dịch lại. Bản xcross tạm trong `tmp/` có nhánh dùng lại
bundle khi `TN247_INSTALL_BUILT_RELEASE=1`; chỉ dùng cho artifact release đã
kiểm tra ở trên, không áp dụng biến này khi cần build nguồn mới. SDK và CLI
portable gốc vẫn giữ nguyên. Release không có hot reload; chỉnh UI tiếp theo
quay lại `scripts/debug-ios.ps1`.

## Thanh tab Liquid Glass

Đã build/ký/cài/chạy bản dùng `liquid_glass_widgets` 1.26.1 trên iPhone. Sáu
shader đã có trong app bundle, plugin SwiftPM compile thành công. Màn home vẫn
giữ phiên Supabase. Đã chụp và xem `tmp/iphone-glass-tabs.png` (ignored): thanh
tab nổi dạng pill, nhãn/icon rõ và mục đang chọn màu đất nung. Người dùng đã
bấm Ôn tập rồi Cá nhân, xác nhận chuyển bình thường.

Chất lượng `standard`, blur 8, không glow/chromatic aberration. Theme sáng/tối
và compatibility bridge trong app builder; prewarm trong khi intro hiện.
Text scale lớn dùng thanh Cupertino cho nhãn xuống dòng. 32 test qua, gồm chuyển
5 tab sáng/tối, giữ vị trí cuộn và các layout chữ lớn. Đây là xác minh chức năng
và bố cục trong bản debug; chưa có đo FPS/raster/GPU bằng profile.

Log local: `tmp/xcross-debug-glass-tabs.log` (ignored). Giữ debug session cho `r`/`R`;
lần cài lại này cần thiết vì thêm shader/plugin native, các chỉnh UI tiếp theo
tiếp tục dùng hot reload.

## Google đăng nhập native

Luồng sau đăng nhập (09/12/2026): giữ nguyên màn đăng nhập với hai nút
Google/GitHub, khóa nút và hiện spinner ngay bên dưới khoảng 650 ms rồi tự
chuyển `/home`. Đã bỏ nội dung “Chào mừng trở lại” và nút “Về trang cá nhân”.
Delay không khởi động lại khi cùng tài khoản refresh; hủy khi mất phiên hoặc rời
màn. Widget test kiểm tra vị trí spinner và tự chuyển trang. Đã cập nhật qua
phiên debug; chưa thực hiện lại đăng nhập OAuth thật cho thay đổi chuyển màn này.

Đã build Google SDK và `google_sign_in_ios` 6.4.0 bằng SwiftPM qua xcross 2.1.3,
cùng bốn plugin native hiện có. Lượt đầu SwiftPM mất 4 phút 47 giây, gồm warmup
module và tải/build các dependency Google. App bundle đã kiểm tra giữ
`GIDClientID`, reversed URL scheme và các resource bundle Google. Log ignored:
`tmp/xcross-debug-google-native.log`. Đã ký/cài/mở trên iPhone; Google hiển thị
hộp thoại xác thực hệ thống. Người dùng hoàn tất chọn tài khoản và xác nhận app
đã hiện tài khoản. Sau hot restart 4.0 giây vẫn vào trang chủ, xác minh phiên
Supabase được khôi phục. Ảnh ignored: `tmp/iphone-google-native-signed-in.png`,
`tmp/iphone-google-native-restored.png`.

`ios_debug_plugins.dart` đăng ký thêm `GoogleSignInIOS` để tránh mất implementation
Dart sau `R`. Google native dùng ID token/access token đổi phiên Supabase; GitHub
giữ callback PKCE. Cấu hình xem `auth-setup.md`. Đã xác minh Google native và
khôi phục phiên qua hot restart; chưa thử logout, hủy sheet, đổi tài khoản hoặc
cold launch thực tế sau kill process cho bản native này. Android chưa đổi native.

## Fade từ logo sang màn chào mừng

Ngày 09/12/2026 đổi intro thành nền đất nung `#8C492D` phủ toàn màn hình,
chỉ có logo kem ở chính giữa. Logo dùng lại hình đã duyệt, render bằng color mask
để bỏ viền vuông của nền ảnh; không có tên app, mô tả hoặc spinner. Chuyển động
1100 ms: giữ ngắn → scale 1,18 → scale 0,9 → fade sang màn đích. Chỉ hiện thông
báo/nút thử lại khi khởi tạo lỗi; Reduce Motion bỏ scale/fade. Nền launch native
iOS/Android cũng đổi sang đất nung. Analyzer sạch, 45 test mobile qua, trong đó
7 test startup; ảnh render local tại `tmp/startup-middle.png` (ignored).

Ảnh logo được precache và chờ một frame vẽ trước khi bắt đầu scale, tránh trường
hợp debug giải mã ảnh chậm làm mất đoạn phóng to. Đã build/ký/cài/chạy bản debug
mới và hot restart qua xcross; bộ frame thật nằm tại
`tmp/ios-startup-brand-frames-3/` (ignored): `frame-003.png` có logo lớn trên nền
đất nung, `frame-005.png` có logo đã nhỏ lại và trang chủ hiện xuyên qua lúc fade.
Phiên đăng nhập vẫn được khôi phục. Giữ phiên debug cho `r`/`R`; chưa thử cold
launch của bản mới hoặc kiểm tra splash native/animation trên Android.

App đích được dựng trong lúc intro chạy. Sau khi intro và dịch vụ sẵn sàng,
`AnimatedOpacity` làm toàn bộ lớp intro phía trên mờ dần trong 800 ms. Màn app
không bị unmount/rebuild giữa chuyển cảnh; khóa tương tác và ẩn semantics của
màn bên dưới cho đến khi fade xong. Reduce Motion bỏ fade.

Đã ghi các khung hình thật trên iPhone trong một lần hot restart qua DVT:
`tmp/ios-startup-frames/frame-003.png` là intro còn rõ, `frame-004.png` ghi được
logo/chữ mờ với màn chào mừng hiện phía sau, `frame-005.png` là màn đích hoàn
chỉnh. Metadata thời gian tại `tmp/ios-startup-frames/frames.json`; tất cả ignored.
Đây là bằng chứng trong phiên debug, không chỉ ảnh chụp sau chuyển cảnh.

## Intro khi khởi động

Đã cài bản debug có intro logo (fade/scale, vòng viền tan dần và chữ xuất hiện
nối tiếp) trên iPhone. Tên app dùng Be Vietnam Pro và mô tả “Luyện phỏng vấn IT”.
Mở theo route mặc định đã vào màn chào mừng/đăng nhập; ảnh chụp sau intro:
`tmp/iphone-after-startup.png` (ignored). Log lần đầu:
`tmp/xcross-debug-startup.log` (ignored). Thời gian hoàn tất lệnh hot restart
không xác nhận khởi tạo dịch vụ thành công; cần kiểm tra UI sau restart.

Đã xem các frame animation render bằng Flutter tại `tmp/startup-*.png`.
6 widget test startup kiểm tra chờ khởi tạo/intro, prebuild/fade giữa chừng, phiên
đã lưu, retry, giữ callback và Reduce Motion/chữ lớn/ngang; toàn bộ mobile có 26 test qua.
Chưa xác minh VoiceOver hoặc Reduce Motion trực tiếp trên iPhone, cũng chưa chạy
bản splash mới trên Android. Giữ phiên iOS để chỉnh chuyển động bằng hot reload;
`R` chạy lại main/intro mà không cần cài app lại.

## Logo app

Logo đã duyệt nằm tại `mobile/assets/branding/app-logo-v1.png`. Bộ icon native
được sinh từ `mobile/flutter_launcher_icons.yaml`. Ngày 08/12/2026 đã build, ký,
cài và mở bản debug mới trên iPhone; icon đọc lại từ SpringBoard khớp mẫu mới
(`tmp/iphone-installed-app-icon.png`, ignored). Debugger đã kết nối và sẵn sàng
hot reload. Log của lần chạy này: `tmp/xcross-debug-logo.log` (ignored).

Thay launcher icon cần cài lại app; các thay đổi UI thông thường vẫn dùng `r`/`R`.

Máy Windows hiện dùng `E:\DATN\xcross`. Không chạy Flutter từ một SDK khác.
Từ `mobile/`, khi iPhone đã kết nối và tin cậy máy tính:

```powershell
& 'E:\DATN\xcross\xcross.cmd' flutter doctor
powershell -NoProfile -ExecutionPolicy Bypass -File ../scripts/debug-ios.ps1
```

Launcher gọi `run` để build, ký, cài và khởi chạy app. Có thể thêm
`-DeviceUdid <device-id>` nếu kết nối nhiều thiết bị, `-Route /login` để debug màn
chào mừng; không đổi route khởi động mặc định của mã nguồn. Không commit file cấu
hình local hoặc log chứa token OAuth.

Khi chỉnh UI liên tục, giữ nguyên phiên debug: dùng `r` cho hot reload, `R` khi
cần khởi tạo lại trạng thái Dart. Không gọi lại `flutter run`/build cho mỗi lần sửa.
Chỉ build/cài lại khi thay đổi không thể đồng bộ trong phiên hiện tại.

### Đăng ký plugin sau hot restart

Đã tái hiện trên iPhone với xcross 2.1.3: sau `R`, SharedPreferences gọi nhầm kênh legacy
`plugins.flutter.io/shared_preferences` và báo `MissingPluginException` ở
`getAll`; startup hiện nút thử lại. Library registrant vẫn có trong isolate,
nhưng các implementation Dart không được đăng ký lại. Chỉ bổ sung compiler
define `flutter.dart_plugin_registrant` không khắc phục được trên phiên đã thử.

`mobile/lib/app/ios_debug_plugins.dart` gọi API `registerWith()` chính thức của
SharedPreferencesFoundation, PathProviderFoundation và UrlLauncherIOS ở mỗi
isolate **chỉ khi debug iOS**. `bootstrap()` thực hiện bước này trước khi nạp dịch
vụ. Các plugin native đã có trong app; không đổi storage, cache key hoặc xóa dữ
liệu. Ba package implementation được khai báo trực tiếp vì sử dụng API của chúng.
Release và các nền tảng khác vẫn dùng đăng ký tự động. Khi xcross khắc phục cơ chế
này, kiểm tra lại cold run và `R` trước khi bỏ workaround. Launcher
`scripts/debug-ios.ps1` giữ các tùy chọn debug/thiết bị/route ở một nơi.

Sau sửa đã hot reload rồi hot restart hai lần liên tiếp (7.0 và 3.9 giây).
Đã xem ảnh iPhone sau mỗi lần: đều vào màn đăng nhập, không còn màn thử lại.
Ảnh ignored: `tmp/iphone-startup-plugins-registered.png`,
`tmp/iphone-startup-second-restart.png`. Log có cả lần lỗi trước sửa và lần thành
công sau sửa: `tmp/xcross-debug-startup-fixed.log`. Phiên debug được giữ mở.

Tham khảo [xcross hot reload](https://xcross.sh/docs/hot-reload/) và phần
`flutter_tools/lib/src/compile.dart` trong Flutter SDK: Flutter truyền define
registrant khi khởi chạy compiler cho debug.

## Sửa lỗi module CRT của bộ portable

Trong lần build ngày 08/12/2026, SwiftPM không biên dịch được manifest, báo thiếu
`_complex`, `ucrt`. Probe chỉ chứa `import CRT` cũng thất bại, nên lỗi nằm ở host
toolchain trước khi biên dịch plugin iOS.

Các file modulemap chính thức đã có dưới:

```text
E:\DATN\xcross\tools\swift\Platforms\6.4.3\Windows.platform\Developer\SDKs\Windows.sdk\usr\share
```

Nhưng chưa được đặt cạnh các header MSVC/Windows SDK. Đã bổ sung bốn file còn thiếu,
không ghi đè file có sẵn:

| File nguồn | Đích trong `E:\DATN\xcross\tools\msvc\` |
| --- | --- |
| `ucrt.modulemap` | `Windows Kits\10\Include\10.0.26100.0\ucrt\module.modulemap` |
| `vcruntime.modulemap` | `VC\Tools\MSVC\14.44.35207\include\module.modulemap` |
| `winsdk_shared.modulemap` | `Windows Kits\10\Include\10.0.26100.0\shared\module.modulemap` |
| `winsdk_um.modulemap` | `Windows Kits\10\Include\10.0.26100.0\um\module.modulemap` |

Probe `swiftc -typecheck` đã qua sau bước này. Đây là sửa chữa trên bộ SDK portable
của máy hiện tại, không nằm trong Git và không phải thay đổi mã nguồn plugin.
Nếu chuyển máy hoặc thay phiên bản SDK, kiểm tra đường dẫn thực tế trước khi áp dụng.

Theo dõi riêng các mốc: build Dart → build plugin SwiftPM → runner → signing → cài
→ attach debugger → UI thực tế → callback OAuth → lưu/khôi phục phiên. Thành công
ở mốc trước không chứng minh mốc sau đã hoạt động.

## Kết quả trên máy thật ngày 08/12/2026

- iPhone iOS 27 được doctor nhận; toolchain và phiên Apple ID sẵn sàng.
- Dart, native assets, bốn plugin SwiftPM và runner build thành công sau sửa modulemap.
- Chọn bundle ID original của dự án; xcross lưu `bundle_id: original` vào pubspec.
  App `site.tracnghiem247.tracnghiem247` được ký, cài và mở ở route `/login`.
- Debugger đã attach, VM Service được forward về localhost, hot reload bằng `r` qua.
- Không có quyền Administrator cho kernel RSD tunnel; `xcross flutter run` tự dùng
  userspace tunnel (usbmux + loopback) và đã chạy được. Không cần nâng quyền chỉ để
  thay tunnel khi đường userspace đang hoạt động.
- Đã chụp và xem màn chào mừng thật tại `tmp/iphone-welcome.png`. Ảnh xem trước widget
  sáng/tối ở `tmp/welcome-light.png`, `tmp/welcome-dark.png`; đều là artifact ignored.
- App bundle nằm tại `mobile/build/xcross-ios/tracnghiem247.app`. Info.plist của bản
  đã ký giữ đúng URL scheme `vn.tracnghiem247.app`.
- Lần OAuth đầu về `localhost`; sau khi người dùng thêm callback mobile vào Redirect
  URLs của Supabase, app nhận phiên và hiển thị tài khoản thật. Đã xem ảnh chụp
  `tmp/iphone-auth-return.png`.
- Hot restart bằng `R` hoàn tất trong 7.1 giây; app vẫn hiển thị tài khoản đăng nhập,
  xác minh phiên được khôi phục qua adapter secure storage. Ảnh:
  `tmp/iphone-auth-restored.png`. Chưa thay thế thử cold launch sau khi kill process.
- Chưa kiểm thử riêng từng provider, logout và cold launch trên thiết bị. Giữ phiên
  xcross đang chạy để người dùng tiếp tục debug; không lưu token hoặc email vào tài liệu.

## Cập nhật minh họa IT

Đã thay asset bằng `mobile/assets/auth/welcome-it.png`: lập trình viên làm việc
trong căn phòng có cửa sổ, ánh nắng và cây xanh theo ảnh tham chiếu. Bản debug mới
đã được cài, attach debugger và xem trên iPhone; ảnh chụp tại
`tmp/iphone-welcome-it-room.png`. Phiên đăng nhập vẫn được hiển thị sau cập nhật.

Lần cài lại này chờ khoảng 5 phút khi app debug cũ còn chạy. Sau khi xác định đúng
PID của app và gửi SIGTERM, bước cài đặt hoàn tất và attach lại thành công. Khi chỉ
chỉnh UI, tiếp tục dùng phiên debug/hot reload hiện tại thay vì cài lặp.

# Đăng nhập Google và GitHub

## Admin Web

Admin hiện chỉ hiển thị đăng nhập Google, dùng PKCE với cùng project Supabase;
không dùng native Google SDK. Adapter GitHub cũ vẫn giữ tương thích.
Site URL là `https://admin.tracnghiem247.click`. Auth → URL Configuration → Redirect
URLs cần có cả `http://localhost:8081/auth/callback` và
`https://admin.tracnghiem247.click/auth/callback`; giữ nguyên các callback mobile.
Redirect được tạo theo origin trang đang mở, không ép local về production.
Server cần SPA fallback cho path callback. Callback tại Google/GitHub vẫn giữ
`https://yfckoueypahwxajjhqmb.supabase.co/auth/v1/callback`.

Admin đọc profile/role từ backend `/v1/me`, chỉ mở UI cho admin/expert. Tài khoản
Google/GitHub mới vẫn chỉ có learner. Grant admin không tự đồng nghĩa expert:
người duyệt công bố khung cần expert. Client không cấp quyền hoặc tin user metadata.
Web session dùng browser storage prefix riêng; logout không đăng xuất mobile.
Owner đã xác nhận đăng nhập Google thật thành công ở cả local và production sau
khi lưu hai redirect URLs. Local API dùng cổng 8000, Admin dùng 8081; production
gọi API HTTPS riêng. Không đổi URL API chỉ vì callback dùng HTTPS.

Sau khi SDK xử lý xong callback, Admin thay history entry về `/#/frameworks`
(hoặc giữ hash route hiện có), tránh `/auth/callback#/frameworks`. Không reload,
không đổi session/cache key, không xóa code/error chưa được xử lý. Regression
Edge cô lập dùng PKCE synthetic xác minh thứ tự exchange → dọn URL, giữ phiên
khi reload và không exchange lại; đây không phải lần đăng nhập Google live mới.
Xem [hướng dẫn Admin](../admin_web/README.md).

App chỉ có Google và GitHub. Google trên iOS/Android dùng SDK native `google_sign_in`
để nhận ID token/access token rồi đổi lấy phiên Supabase bằng `signInWithIdToken`.
GitHub và Google trên các nền tảng còn lại tiếp tục dùng OAuth PKCE. Chỉ phiên
Supabase được dùng làm phiên app; không coi việc chọn tài khoản Google hoặc mở
trình duyệt là đăng nhập thành công.

## Google native trên iOS

- Bundle ID: `click.hwungg.iterprep`.
- iOS Client ID: `868863050190-b0uimnmfd686g0t3arkkekpa2obs939r.apps.googleusercontent.com`.
- Khi đổi sang IterPrep ngày 09/12/2026, người dùng cung cấp lại cùng iOS Client ID
  cho Bundle ID mới. Cấu hình Google Cloud của client phải khớp Bundle ID ở trên;
  lần Google native trên app ID mới cần được xác minh trên thiết bị.
- Web Client ID (`serverClientId`): `868863050190-l15ur46ggqguv0caob9k4915bag2rror.apps.googleusercontent.com`.
- Hai ID là cấu hình công khai; được truyền qua `GOOGLE_IOS_CLIENT_ID` và
  `GOOGLE_WEB_CLIENT_ID` trong file local `mobile/config/development.json`.
- `Info.plist` chứa `GIDClientID` và reversed iOS URL scheme; giữ scheme callback
  Supabase hiện có để GitHub tiếp tục hoạt động. Không thêm client secret vào app.
- Supabase Google provider cần Client IDs gồm Web trước, iOS sau, phân cách bằng
  dấu phẩy. Người dùng đã xác nhận lưu và bật Skip nonce checks theo hướng dẫn
  native iOS. Ngày 08/12/2026 người dùng đã hoàn tất Google native trên iPhone,
  xác nhận app hiện tài khoản; sau hot restart vẫn vào trang chủ không cần đăng
  nhập lại. Xem bằng chứng/giới hạn tại `ios-debug.md`.
- Không dùng Firebase Auth. Không yêu cầu quyền ngoài email/profile.
- Hủy sheet Google không tạo phiên hoặc báo lỗi; controller mở lại nút. Sau đăng
  xuất Supabase local, xóa trạng thái đăng nhập Google SDK nếu đã khởi tạo.

## Google native trên Android

- Package: `click.hwungg.iterprep`.
- Android OAuth Client ID do người dùng cung cấp:
  `868863050190-0nvfi7jf51s8pbps75kvt0vliavkiln2.apps.googleusercontent.com`.
- SHA-1 đọc trực tiếp từ APK debug ngày 09/12/2026:
  `2D:58:31:1F:99:31:0F:3E:77:48:49:92:CB:F1:53:DA:DF:7B:06:6B`.
  Google Cloud Android client cần khớp package và certificate ký. Khi đổi key
  ký hoặc dùng Play App Signing, đăng ký fingerprint tương ứng cho bản đó.
- SDK Android dùng `GOOGLE_WEB_CLIENT_ID` làm `serverClientId`, không truyền
  iOS/Android client vào tham số `clientId`. Android client chỉ đăng ký trong
  cùng Google Cloud project; ID token có audience là Web client đã cấu hình
  với Supabase. Không thêm client secret hoặc google-services.json vào app.
- Native adapter được bật cho cả Android/iOS, chỉ yêu cầu iOS client trên iOS.
  18 test auth qua, gồm kiểm tra Android không phụ thuộc iOS client, audience
  Web, hủy đăng nhập, đổi token và logout Supabase. Các kiểm tra tự động dùng fixture.
- Đã cài APK debug mới và bấm Google trên Pixel 5/API 33: hộp thoại native
  “Choose an account” hiển thị logo/tên IterPrep. Screenshot ignored:
  `tmp/iterprep-google-native-sheet.png`. Người dùng đã chọn tài khoản và xác
  nhận vào màn chọn vị trí/trang chủ. Đây là xác minh Google native + phiên
  Supabase trên emulator; chưa thử cold launch, logout hoặc Android vật lý.
- Khi chạy API localhost trên Android Emulator, dùng `adb reverse tcp:8000
  tcp:8000`; backend debug hiện có chạy tại `127.0.0.1:8000`. Không thay URL
  API production hoặc đưa database credentials vào client.

Tham khảo [plugin Android](https://pub.dev/packages/google_sign_in_android).

Mã SDK nằm ở `auth/data/native_google_sign_in.dart`; repository thực hiện đổi token
với Supabase, UI chỉ gọi controller. Không ghi Google token vào log/preferences.
xcross hot restart đăng ký thêm `GoogleSignInIOS` trong `app/ios_debug_plugins.dart`.

Tham khảo [Supabase Google native](https://supabase.com/docs/guides/auth/social-sign-in/auth-google?platform=flutter)
và [cấu hình plugin iOS](https://pub.dev/packages/google_sign_in_ios).

## Cấu hình client

File `mobile/config/development.json` chứa Project URL và publishable key người dùng
cung cấp, được Git bỏ qua. Máy khác có thể sao chép `development.example.json`
rồi điền hai giá trị công khai. Không điền OAuth client secret, service-role key
hoặc khóa R2 vào Flutter.

Chạy từ `mobile/` bằng SDK portable hiện có:

```powershell
& 'E:\DATN\xcross\flutter.cmd' run -d chrome --web-port 8080 --dart-define-from-file=config/development.json
```

Không truyền cấu hình hoặc khởi tạo thất bại thì app vẫn mở được; hai nút đăng nhập
bị vô hiệu hóa và có thông báo. Kiểm tra mới nhất ngày 08/12/2026 qua endpoint
công khai `GET /auth/v1/settings`: Google và GitHub đều đã bật.
Điểm bắt đầu OAuth với PKCE trả HTTP 302 đến `accounts.google.com` và `github.com`
cho cả redirect mobile và Web preview. Đây chỉ là kiểm tra khởi tạo OAuth; chưa
xác nhận callback được allowlist, đăng nhập thành công, đổi code lấy phiên hoặc
lưu/khôi phục phiên trên thiết bị.

## Bật hai provider

Callback phía nhà cung cấp OAuth là:

```text
https://yfckoueypahwxajjhqmb.supabase.co/auth/v1/callback
```

1. **Google:** trong Google Auth Platform, cấu hình ứng dụng/consent screen và
   audience. Ứng dụng phục vụ người dùng thật chọn External và Publish app để
   chuyển sang Production. Chỉ dùng các scope `openid`, `email`, `profile` cho
   đăng nhập. Xác minh thương hiệu là bước riêng để hiển thị tên/logo trên consent
   screen; xem [trạng thái OAuth](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview)
   và [brand verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification).
   Tạo OAuth client loại **Web application**, thêm callback ở trên vào
   Authorized redirect URIs. Đặt Client ID và Client Secret vào Google provider
   trong Supabase Authentication → Sign In / Providers rồi bật provider.
2. **GitHub:** tạo OAuth App tại GitHub Settings → Developer settings → OAuth Apps.
   Đặt Authorization callback URL theo callback ở trên. Chép Client ID và Client
   Secret vào GitHub provider trong Supabase rồi bật provider.

Không cần quyền đọc repository GitHub. Hướng dẫn chính thức:
[Google](https://supabase.com/docs/guides/auth/social-sign-in/auth-google),
[GitHub](https://supabase.com/docs/guides/auth/social-sign-in/auth-github).

## Callback quay về app

Trong Supabase Authentication → URL Configuration, thêm chính xác hai Redirect URLs:

```text
click.hwungg.iterprep://login-callback
http://localhost:8080/auth/callback
```

Callback của Google/GitHub về Supabase và redirect từ Supabase về app là hai địa chỉ
khác nhau. Khi dùng domain Web thật, thêm `https://<domain>/auth/callback` vào
allowlist. Web hiện dùng path URL strategy; máy chủ phải phục vụ `index.html` cho
đường dẫn `/auth/callback` (SPA fallback), qua HTTPS ở môi trường triển khai.

Android đã khai báo INTERNET, intent filter và tắt Flutter deep linking mặc định.
iOS đã đăng ký URL scheme và tắt Flutter deep linking mặc định; Supabase/app_links
phụ trách đổi callback lấy phiên. Adapter chỉ nhận đúng scheme/host trên mobile
hoặc đúng origin/path trên Web. Xem [hướng dẫn deep link của Supabase](https://supabase.com/docs/guides/auth/native-mobile-deep-linking).

## Lưu phiên và ranh giới

- Mobile: adapter `flutter_secure_storage` cho phiên và PKCE verifier, namespace theo
  project. Trên iPhone đã thử OAuth thật và khôi phục phiên sau hot restart; chưa
  kiểm thử logout/cold launch hoặc Keystore trên Android.
- Web preview: dùng storage mặc định của Supabase trong trình duyệt, không có bảo đảm
  mã hóa tương đương Keychain/Keystore. PKCE verifier phải còn ở cùng trình duyệt khi quay lại.
- Đăng xuất dùng `SignOutScope.local`, không kết thúc phiên ở thiết bị khác.
- Tên/email chỉ để hiển thị. Không suy ra quyền Admin/Content Expert từ user metadata.
  Backend hiện chưa xác thực bearer token; chưa có profiles/roles hoặc RLS nghiệp vụ.
- Mục tiêu nghề nghiệp vẫn là cache preview trên thiết bị, chưa đồng bộ theo tài khoản.
- Không thêm plugin đăng nhập Google/GitHub native; sử dụng trình duyệt và các plugin
  Supabase hiện có. SwiftPM plugins đã build, app đã ký/cài/chạy debug trên iPhone iOS 27
  bằng xcross. Đã xác minh URL scheme trong bundle đã ký, callback OAuth thật và
  khôi phục phiên sau hot restart. Chưa kiểm thử riêng từng provider trên thiết bị.

### Nếu đăng nhập xong về localhost

Kiểm tra Supabase Authentication → URL Configuration → Redirect URLs đã có chính xác
`click.hwungg.iterprep://login-callback` rồi Save. Callback ở provider Google/GitHub vẫn
là `https://<project-ref>.supabase.co/auth/v1/callback`; đó là chặng khác trong luồng.
Nếu redirect mobile chưa được cho phép, Site URL mặc định `localhost` là dấu hiệu cần
kiểm tra đầu tiên. Không dùng lại code của lần đăng nhập trước: quay về app, thử lại
đăng nhập từ đầu để có PKCE/code mới. Nếu vẫn lỗi, đối chiếu URL đích thực tế và log Auth.

Đã gặp và xử lý trường hợp này trên iPhone ngày 08/12/2026: người dùng thêm callback
mobile vào allowlist, lần đăng nhập mới quay về app thành công và hiển thị tài khoản.

## Kiểm thử kết nối thật sau khi cấu hình

Thử từng provider: mở app → Cá nhân → Tài khoản → đăng nhập → callback → kiểm tra
tên/email → mở lại app → đăng xuất → mở lại để xác nhận phiên đã xóa. Thử thêm từ
chối quyền, đóng trình duyệt, mất mạng và callback sai/đã dùng. Xác minh cả app đang
chạy và app bị đóng trước khi nhận callback, đặc biệt trên Android/iOS thật.

Test local dùng repository giả, platform channel giả và Supabase SDK với session
fixture; chúng không thay thế đăng nhập Google/GitHub thực tế hoặc kiểm thử thiết bị.

# Trạng thái khung phát triển

## Hiện có

| Phần | Trạng thái |
| --- | --- |
| Flutter mobile | Khởi chạy, 5 tab giữ trạng thái, trang con, xử lý route không tồn tại |
| Màn mở đầu | Logo hiện dần/scale nhẹ, chữ xuất hiện nối tiếp; preload màn đích rồi fade intro 800 ms; giữ deep link, retry và Reduce Motion; 6 test startup đã qua, đã ghi được frame đang fade trên iPhone |
| Android debug | Đã chạy trên BlueStacks 5 Android 9/x64, xem màn chào mừng và thử hot reload; SDK/JDK/cache đặt trong E:\DATN |
| Mục tiêu nghề nghiệp | Danh mục mẫu, chọn/lưu cục bộ; chưa đọc khung từ máy chủ |
| Sáng/tối | Mobile, lưu tùy chọn trên thiết bị |
| M05 chuẩn bị đánh giá | Trạng thái chưa kết nối; không mở phiên |
| M07/M13 hồ sơ và lịch sử | Trạng thái trống |
| M01–02 Auth mobile | Google/GitHub OAuth, callback, theo dõi phiên và đăng xuất đã có code; đã thấy callback đăng nhập thật và khôi phục phiên sau hot restart trên iPhone; chưa kiểm thử riêng từng provider và đăng xuất thật |
| Google native iOS | Đã build/ký/cài/chạy qua xcross; người dùng hoàn tất native Google và app hiện tài khoản. Hot restart 4.0 giây vẫn vào home, khôi phục phiên Supabase. Hủy/retry/logout có test; chưa thử các trường hợp này trên máy thật |
| Màn chào mừng | Giao diện theo ảnh tham chiếu: minh họa offline, nền kem, hai nút pill; có sáng/tối, cuộn cho màn thấp/chữ lớn; đã xem trên iPhone thật |
| M06/M08–12 | Chưa có nghiệp vụ đánh giá, luyện tập hoặc AI |
| Web quản trị | Shell/menu responsive và trang trống; chưa phân quyền/xác thực |
| FastAPI | `/health`, cấu hình và router `/v1` rỗng |
| Supabase/research | Chỉ cấu trúc thư mục, chưa schema/RLS/thuật toán |
| Lưu trữ file | Đã chọn Cloudflare R2; Supabase Cloud giữ Auth/DB. Chưa tạo bucket hoặc tích hợp R2 |
| Deploy | Compose local và Caddy mẫu; chưa triển khai hoặc xác minh Docker runtime |
| CI | File workflow; chưa chạy trên GitHub |
| Thư viện API/Auth/model | Mobile Auth có adapter Supabase và secure storage/PKCE; đã khôi phục phiên sau hot restart trên iPhone; Web dùng browser storage; chưa kiểm thử cold launch/Android |
| Tổ chức mã nguồn | Flutter chia feature; career tách domain/data/presentation, route từng feature, widget dùng chung tách file; Operations backend tách router/schema/service |

## Kiểm tra local ngày 08/12/2026

- Mobile: `flutter analyze` sạch; 30 test qua: 11 widget test và 19 test repository/controller/adapter.
  Bao gồm đọc cache cũ, dữ liệu lỗi, lưu/đọc lại, lỗi lưu và phục hồi, chặn lưu lặp,
  các route, màn hình hẹp/ngang/tablet, theme tối và chữ lớn.
  Auth kiểm tra cả hai provider với SDK, PKCE URL, callback đúng/sai, phiên hết hạn,
  lỗi callback trong lúc mở trình duyệt, retry/chặn lặp, hiển thị tài khoản/đăng xuất
  và adapter secure storage qua platform channel giả.
- Admin: `flutter analyze` sạch; 3 widget test qua cho menu và các route ở desktop/hẹp/ngang.
- Hai app đã build Web release trước lần sửa UI chào mừng; mobile mới tiếp tục qua
  analyzer, 30 test và build iOS debug cho giao diện mới; fade mới đã cập nhật qua hot reload/restart.
- iOS: xcross 2.1.3 build Dart, SwiftPM plugins và runner thành công, ký/cài/chạy trên
  iPhone iOS 27. Debugger attach và hot reload (`r`) đã qua. Bundle ID
  `site.tracnghiem247.tracnghiem247`; artifact tại `mobile/build/xcross-ios/tracnghiem247.app`.
  Đã chụp UI thực tế tại `tmp/iphone-welcome.png` (ignored). Bản cài giữ URL scheme
  `vn.tracnghiem247.app` và `FlutterDeepLinkingEnabled=false`.
- Backend: Ruff check/format sạch; 2 test qua. Có một cảnh báo deprecation từ
  Starlette/httpx trong dependency kiểm thử, không làm thất bại test.
- Cấu trúc: kiểm tra import và ranh giới source không phát hiện domain phụ thuộc
  UI/IO hoặc presentation gọi Dio/Supabase/SharedPreferences trực tiếp.
- Cấu hình: JSON và metadata Android/iOS hợp lệ; `docker compose config --quiet` qua.
- Android: đã tạo/cài/mở APK debug trên BlueStacks 5, xác nhận đúng activity và
  xem màn hình thực tế; hot reload qua trong 313 ms. Xem `android-debug.md`.

Đã đọc được cấu hình Auth công khai từ Supabase Cloud: Google/GitHub đã bật.
Khởi tạo OAuth PKCE cho redirect mobile/Web trả HTTP 302 đến đúng nhà cung cấp.
Lần thử đầu trên iPhone về `localhost`. Sau khi người dùng thêm chính xác callback
mobile vào Redirect URLs của Supabase, OAuth đã quay về app và hiển thị tài khoản
thật. Đã chụp UI sau callback và sau hot restart: phiên đăng nhập được khôi phục.
Chưa kiểm thử riêng từng provider trên máy thật, đăng xuất thật, cold launch sau kill,
OAuth Android, thiết bị Android vật lý, trình đọc màn hình, Docker runtime hoặc CI trên GitHub.

## Các bước tiếp theo

1. Hoàn tất ma trận Auth: từng provider, đăng xuất, cold launch và Android theo `docs/auth-setup.md`.
   Tiếp theo chốt schema Identity/Content, migrations, seed/RLS và xác thực bearer token ở backend.
2. Nối danh mục, mục tiêu, readiness, quyền/sở hữu và API DTO.
3. Hiện thực Rasch/EAP, phiên đánh giá, ghi lượt chống lặp, khôi phục/hủy và công bố kết quả.
4. Hiện thực chẩn đoán/GACAT, điều kiện đủ bằng chứng và cấu hình có phiên bản.
5. Nối Learning/RAG/Agent, kiểm duyệt, lộ trình xác nhận và đánh giá lại độc lập.
6. Hoàn thiện nghiệp vụ Web quản trị theo quyền, kiểm thử tích hợp và thiết bị thật.
7. Thực nghiệm, triển khai, kiểm tra tải và báo cáo với bằng chứng thu được.

Các bước này là lộ trình, chưa phải công việc đã hoàn thành hoặc số liệu đã kiểm định.

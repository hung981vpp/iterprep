# App người học

Flutter Cupertino, Riverpod, GoRouter. Chạy từ thư mục này theo hướng dẫn ở
[README gốc](../README.md).

`lib/app/` chứa bootstrap và ghép route; `core/` chia thành `config/`, `storage/`,
`theme/`, `navigation/`; `shared/widgets/` chứa từng widget dùng chung;
`features/` chia theo nghiệp vụ. Xem [kiến trúc chi tiết](../docs/architecture.md).

Feature `career/` là mẫu đã tách `domain/`, `data/`, `presentation/`. Màn hình chỉ
hiển thị trạng thái của controller; repository xử lý cache và DTO. `career.dart`
chỉ export API công khai cho feature khác, không chứa triển khai lưu dữ liệu.
Các provider ghép adapter nằm ở `career_providers.dart`.

Đã có 5 tab và mục tiêu mẫu lưu cục bộ. Đánh giá, hồ sơ năng lực, luyện tập,
AI và lịch sử đang ở trạng thái khung. Không có kết quả đo mẫu giả làm thật.
Auth đã có Google/GitHub qua Supabase, callback, theo dõi phiên và đăng xuất.
Google iOS dùng SDK native rồi đổi ID token/access token lấy phiên Supabase;
GitHub và các nền tảng khác giữ OAuth PKCE. Cấu hình local có thêm
`GOOGLE_IOS_CLIENT_ID` và `GOOGLE_WEB_CLIENT_ID`; không chứa client secret.
Xem [cấu hình và giới hạn kiểm thử](../docs/auth-setup.md); hai provider đã bật trên
Supabase Cloud. Đã thấy callback đăng nhập thật và khôi phục phiên sau hot restart
trên iPhone; chưa kiểm thử riêng từng provider/logout/cold launch và Android.

Giao diện Warm Editorial dùng font Lora và Be Vietnam Pro, đóng gói trong
`assets/fonts/` kèm giấy phép OFL. Theme sáng/tối được lưu cục bộ.

`core/config/app_config.dart` khai báo cấu hình công khai; bootstrap khởi tạo Auth.
Chưa có FastAPI client. File local `config/development.json` được Git bỏ qua.
Không đặt khóa OpenAI hoặc Supabase service-role trong Dart hoặc dart-defines.

Build iOS trên máy Windows hiện tại dùng `E:\DATN\xcross\xcross.cmd flutter build`
từ thư mục này. Các lệnh Flutter thông thường dùng launcher `E:\DATN\xcross\flutter.cmd`
hoặc môi trường `portable-env.ps1`. Xem [hướng dẫn iOS ở README gốc](../README.md#ios-với-xcross-portable-trên-windows).
Đã build/ký/cài/chạy debug màn chào mừng trên iPhone iOS 27 bằng xcross, attach debugger
và hot reload thành công. Callback OAuth và khôi phục phiên sau hot restart đã qua; xem
[nhật ký và hướng dẫn debug](../docs/ios-debug.md).

Android đã chạy debug trên BlueStacks 5 và thử hot reload. Từ gốc repo dùng
`scripts/debug-android.ps1`; SDK/JDK/cache của môi trường này nằm trong `E:\DATN`.
Xem [hướng dẫn Android](../docs/android-debug.md). OAuth Android chưa được kiểm thử.

Tests được tổ chức tại `test/app/` và `test/features/<feature>/{data,presentation}/`.
Sau khi sửa DTO annotation, chạy `dart run build_runner build`. Commit file `.g.dart`
cùng nguồn tạo ra nó, không sửa file sinh mã bằng tay.

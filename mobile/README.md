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
AI, lịch sử và xác thực đang ở trạng thái khung. Không có kết quả đo mẫu giả làm thật.

Giao diện Warm Editorial dùng font Lora và Be Vietnam Pro, đóng gói trong
`assets/fonts/` kèm giấy phép OFL. Theme sáng/tối được lưu cục bộ.

`core/config/app_config.dart` mới khai báo các điểm cấu hình công khai, chưa có API client.
Không đặt khóa OpenAI hoặc Supabase service-role trong Dart hoặc dart-defines.

Build iOS trên máy Windows hiện tại dùng `E:\DATN\xcross\xcross.cmd flutter build`
từ thư mục này. Các lệnh Flutter thông thường dùng launcher `E:\DATN\xcross\flutter.cmd`
hoặc môi trường `portable-env.ps1`. Xem [hướng dẫn iOS ở README gốc](../README.md#ios-với-xcross-portable-trên-windows).
Cú pháp CLI đã được kiểm tra; build/ký/cài/chạy app này trên iPhone chưa được xác minh.

Tests được tổ chức tại `test/app/` và `test/features/<feature>/{data,presentation}/`.
Sau khi sửa DTO annotation, chạy `dart run build_runner build`. Commit file `.g.dart`
cùng nguồn tạo ra nó, không sửa file sinh mã bằng tay.

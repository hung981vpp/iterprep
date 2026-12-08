# App người học

Flutter Cupertino, Riverpod, GoRouter. Chạy từ thư mục này theo hướng dẫn ở
[README gốc](../README.md).

`lib/app/` chứa điểm vào và điều hướng; `core/` chứa cấu hình/theme;
`shared/` chứa widget dùng chung; `features/` chia theo nghiệp vụ.

Đã có 5 tab và mục tiêu mẫu lưu cục bộ. Đánh giá, hồ sơ năng lực, luyện tập,
AI, lịch sử và xác thực đang ở trạng thái khung. Không có kết quả đo mẫu giả làm thật.

Giao diện Warm Editorial dùng font Lora và Be Vietnam Pro, đóng gói trong
`assets/fonts/` kèm giấy phép OFL. Theme sáng/tối được lưu cục bộ.

`core/app_config.dart` mới khai báo các điểm cấu hình công khai, chưa có API client.
Không đặt khóa OpenAI hoặc Supabase service-role trong Dart hoặc dart-defines.

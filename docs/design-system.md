# Warm Editorial

Người dùng chọn hướng Warm Editorial tông ấm trong phiên làm việc ngày 08/12/2026.
Màu xanh lam trong ảnh UI/UX v1.0 không khóa giao diện hiện thực. Mã màn hình và
quy tắc nghiệp vụ vẫn được giữ để truy vết.

| Vai trò | Theme sáng | Theme tối mobile |
| --- | --- | --- |
| Nền | `#F7F4EE` | `#1D201C` |
| Bề mặt | `#FFFCF7` | `#282D26` |
| Chữ chính | `#302D28` | `#F6F0E5` |
| Chữ phụ | `#70685D` | `#C3BCAD` |
| Hành động chính | `#8C492D` | `#EDB592` |
| Thẻ mục tiêu | `#394B3F` | `#394B3F` |

Tiêu đề dùng Lora, nội dung dùng Be Vietnam Pro; font đóng gói offline và có giấy phép OFL.
Hai app giữ bản font riêng để build độc lập. Chưa tạo shared package cho toàn bộ UI.

Khoảng cách theo bội số 4/8; nội dung mobile giới hạn độ rộng; dùng SafeArea, cuộn dọc,
nhãn cho nút và trạng thái bằng chữ. Điều khiển dùng Cupertino. Nội dung tính năng chưa
triển khai phải thể hiện trạng thái trống rõ ràng.

Theme tối hiện áp dụng cho mobile; admin khởi đầu với theme sáng. Các kiểm tra widget
không thay thế thử TalkBack/VoiceOver, Dynamic Type và thiết bị Android/iOS thực tế.

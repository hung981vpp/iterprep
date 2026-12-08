# Web quản trị

Ứng dụng Flutter Web riêng, dùng Riverpod và GoRouter. Chạy bằng cổng 8081
theo [README gốc](../README.md).

Hiện có menu responsive và trang trống cho nội dung/vận hành. Tên nhóm Content Expert
và Admin chỉ mô tả chức năng dự kiến, không phải tài khoản hay quyền đã xác thực.
Chưa có thao tác đọc/ghi dữ liệu, đăng nhập hoặc kiểm tra quyền.

`lib/app/`: bootstrap, shell và registry ghép các feature.
`lib/core/config/`, `lib/core/theme/`: cấu hình client công khai và theme.
`lib/shared/`: metadata điều hướng và widget trạng thái trống dùng chung.
`lib/features/<feature>/presentation/`: route và metadata do từng feature sở hữu.

Mười feature đã có điểm đăng ký route riêng. Khi triển khai nghiệp vụ, thay placeholder
trong route của feature đó; thêm `data/` và `domain/` khi có dữ liệu/quy tắc thực tế.
Tests shell/điều hướng nằm trong `test/app/`. Không tạo repository hoặc service rỗng.

Kiểm tra quyền phía máy chủ trước khi nối nghiệp vụ. Admin không mặc định được
duyệt câu hỏi; quyền Content Expert phải được cấp riêng.

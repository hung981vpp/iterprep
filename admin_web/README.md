# Web quản trị

Ứng dụng Flutter Web riêng, dùng Riverpod và GoRouter. Chạy bằng cổng 8081
theo [README gốc](../README.md).

Hiện có menu responsive và trang trống cho nội dung/vận hành. Tên nhóm Content Expert
và Admin chỉ mô tả chức năng dự kiến, không phải tài khoản hay quyền đã xác thực.
Chưa có thao tác đọc/ghi dữ liệu, đăng nhập hoặc kiểm tra quyền.

`lib/app/`: shell, routes và danh mục màn hình.
`lib/core/`: theme và cấu hình client công khai.
`lib/features/`: nơi triển khai từng feature ở bước tiếp theo.

Kiểm tra quyền phía máy chủ trước khi nối nghiệp vụ. Admin không mặc định được
duyệt câu hỏi; quyền Content Expert phải được cấp riêng.

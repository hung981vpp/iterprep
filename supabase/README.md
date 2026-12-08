# Supabase

`migrations/` dành cho SQL DDL, grants và RLS có thứ tự. Hiện chưa có migration hay
schema hoạt động; chưa kết nối hoặc thay đổi dự án Supabase nào.

Khi triển khai: tách dữ liệu nhạy cảm, kiểm tra RLS/quyền kỹ thuật và bảo vệ đáp án,
phiên bản cùng kết quả trước khi nối client. Dữ liệu seed phải phân biệt fixture và dữ liệu thật.

# Trạng thái khung phát triển

## Hiện có

| Phần | Trạng thái |
| --- | --- |
| Flutter mobile | Khởi chạy, 5 tab giữ trạng thái, trang con, xử lý route không tồn tại |
| Mục tiêu nghề nghiệp | Danh mục mẫu, chọn/lưu cục bộ; chưa đọc khung từ máy chủ |
| Sáng/tối | Mobile, lưu tùy chọn trên thiết bị |
| M05 chuẩn bị đánh giá | Trạng thái chưa kết nối; không mở phiên |
| M07/M13 hồ sơ và lịch sử | Trạng thái trống |
| M01–02/M06/M08–12 | Chưa có nghiệp vụ; chưa có xác thực, bài đánh giá, luyện tập hoặc AI |
| Web quản trị | Shell/menu responsive và trang trống; chưa phân quyền/xác thực |
| FastAPI | `/health`, cấu hình và router `/v1` rỗng |
| Supabase/research | Chỉ cấu trúc thư mục, chưa schema/RLS/thuật toán |
| Deploy | Compose local và Caddy mẫu; chưa triển khai hoặc xác minh Docker runtime |
| CI | File workflow; chưa chạy trên GitHub |
| Thư viện API/Auth/model | Đã thêm dependency và lockfile; chưa nối dịch vụ hoặc lưu phiên thật |
| Tổ chức mã nguồn | Flutter chia feature; career tách domain/data/presentation, route từng feature, widget dùng chung tách file; Operations backend tách router/schema/service |

## Kiểm tra local ngày 08/12/2026

- Mobile: `flutter analyze` sạch; 11 test qua: 4 widget test và 7 test repository/controller.
  Bao gồm đọc cache cũ, dữ liệu lỗi, lưu/đọc lại, lỗi lưu và phục hồi, chặn lưu lặp,
  các route, màn hình hẹp/ngang/tablet, theme tối và chữ lớn.
- Admin: `flutter analyze` sạch; 3 widget test qua cho menu và các route ở desktop/hẹp/ngang.
- Hai app: Dart format sạch; đã build Web release với tài nguyên renderer đóng gói cục bộ.
- Backend: Ruff check/format sạch; 2 test qua. Có một cảnh báo deprecation từ
  Starlette/httpx trong dependency kiểm thử, không làm thất bại test.
- Cấu trúc: kiểm tra import và ranh giới source không phát hiện domain phụ thuộc
  UI/IO hoặc presentation gọi Dio/Supabase/SharedPreferences trực tiếp.
- Cấu hình: JSON và metadata Android/iOS hợp lệ; `docker compose config --quiet` qua.

Đây là kiểm tra khung local. Chưa xác minh APK, iOS, trình đọc màn hình, kết nối
dịch vụ, Docker runtime, CI trên GitHub hay luồng end-to-end thật.

## Các bước tiếp theo

1. Chốt schema Identity/Content, migrations, seed kiểm thử và RLS; nối Supabase Auth.
2. Nối danh mục, mục tiêu, readiness, quyền/sở hữu và API DTO.
3. Hiện thực Rasch/EAP, phiên đánh giá, ghi lượt chống lặp, khôi phục/hủy và công bố kết quả.
4. Hiện thực chẩn đoán/GACAT, điều kiện đủ bằng chứng và cấu hình có phiên bản.
5. Nối Learning/RAG/Agent, kiểm duyệt, lộ trình xác nhận và đánh giá lại độc lập.
6. Hoàn thiện nghiệp vụ Web quản trị theo quyền, kiểm thử tích hợp và thiết bị thật.
7. Thực nghiệm, triển khai, kiểm tra tải và báo cáo với bằng chứng thu được.

Các bước này là lộ trình, chưa phải công việc đã hoàn thành hoặc số liệu đã kiểm định.

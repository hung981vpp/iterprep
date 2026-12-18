# HTTP — request, response và trạng thái

Tài liệu thử nghiệm M3 cho Backend Python/Fresher. Nội dung tự biên soạn, cần review trước phát hành học tập.

Client gửi HTTP request có method, đích, headers và có thể có body. Server trả response gồm status, headers và có thể có body. Header và body phục vụ các phần khác nhau của giao tiếp. HTTPS bổ sung bảo vệ cho kết nối bằng TLS.

Ví dụ thử nghiệm là yêu cầu xem danh mục qua GET /catalog. Khi phân tích, người học ghi lại method, đường dẫn, Content-Type, status và JSON body. Nội dung JSON cần được kiểm tra theo hợp đồng API.

Mục tiêu là đọc request/response và phân biệt lỗi kết nối với response HTTP. Tiêu chí hoàn thành là mô tả một exchange thành công và một response lỗi bằng dữ liệu synthetic, không đưa token thật vào bản ghi.

[MDN — Overview of HTTP](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Overview)

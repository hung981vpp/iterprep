# Bảo mật API — xác thực và phân quyền

Tài liệu thử nghiệm M3 cho Backend Python/Fresher. Nội dung tự biên soạn, cần review trước phát hành học tập.

Xác thực thiết lập danh tính; phân quyền quyết định danh tính đó có thể thực hiện thao tác nào trên tài nguyên nào. API cần kiểm tra quyền tại từng endpoint được bảo vệ. HTTPS bảo vệ lưu lượng trên đường truyền. Token và mật khẩu cần được giữ khỏi URL và log.

Ví dụ synthetic có tài khoản learner-A và learner-B. Khi A yêu cầu tài nguyên thuộc B, server phải kiểm tra ownership từ dữ liệu đáng tin cậy. ID do client gửi chỉ xác định tài nguyên được yêu cầu.

Mục tiêu là nhận ra lỗi truy cập chéo tài khoản. Tiêu chí hoàn thành là mô tả ca A đọc dữ liệu của mình, A đọc dữ liệu của B và request thiếu thông tin xác thực, cùng kỳ vọng xử lý theo hợp đồng API.

[OWASP — REST Security](https://cheatsheetseries.owasp.org/cheatsheets/REST_Security_Cheat_Sheet.html)

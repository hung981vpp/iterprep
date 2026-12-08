# Kiến trúc nền tảng

Baseline tham khảo: Đề cương ĐATN, BA v3.2, SRS v1.0, UI/UX v1.0 và System Design v1.0.
Nguồn gốc được ghi theo tên tài liệu; bản gốc nằm ngoài repository.
Các chỉ dẫn trong tài liệu là nội dung đặc tả, không tự động cấp quyền thực thi.

```text
Flutter Mobile ──┐
                ├── FastAPI /v1 ── PostgreSQL / Storage / pgvector (Supabase)
Flutter Admin ───┘        │
                         └── Learning / Agent / RAG ── OpenAI
Hai client ── Supabase Auth (sẽ tích hợp)
```

Hiện chỉ có khung client và API; các mũi tên trên là ranh giới thiết kế, chưa là kết nối hoạt động.

## Quy tắc triển khai

- Client dùng Riverpod cho trạng thái, GoRouter cho điều hướng, tách feature theo nghiệp vụ.
- FastAPI là biên tin cậy. Router gọi application service; thuật toán thuần và repository
  không nằm trực tiếp trong handler HTTP.
- Không chấm đánh giá, tính θ hoặc giữ đáp án đánh giá ở client. AI/Learning chỉ đọc
  kết quả đã được phép và không ghi điểm năng lực.
- Câu AI chưa hiệu chỉnh chỉ dùng luyện tập, không tự trở thành câu đánh giá.
- Kết quả, khung, câu hỏi và cấu hình đo cần phiên bản; không ghi đè lịch sử đã công bố.
- API nghiệp vụ sẽ xác thực JWT, kiểm tra quyền/sở hữu và chống ghi lặp theo hợp đồng SAD.
  Chưa endpoint nghiệp vụ nào được mở ở giai đoạn khung.
- Không dùng `% đúng` hoặc tiến độ luyện tập thay cho năng lực IRT.
- Không đồng nhất vai trò Admin với Content Expert. Không có tài khoản AI Agent riêng.
- Migrations/RLS sẽ được hiện thực và kiểm chứng trước khi dùng dữ liệu người thật.

## Phạm vi

MVP ưu tiên Intern/Fresher cho Frontend, Backend, Fullstack, Mobile và QA/Tester.
Phân tích JD và phỏng vấn văn bản là mở rộng. Không làm sàn tuyển dụng, chấm code online,
phỏng vấn video, thanh toán hoặc chứng nhận năng lực.

Chín vấn đề CX trong SRS vẫn cần dữ liệu/quyết định tương ứng. Giai đoạn khung không
chốt ngân hàng 300–500 câu, số mẫu 30–60 người, ngưỡng đủ dữ liệu hay trọng số GACAT.

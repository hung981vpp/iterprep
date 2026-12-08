# Backend

FastAPI service chia module, không tách microservices. Cách cài đặt/chạy ở
[README gốc](../README.md).

| Module | Trách nhiệm dự kiến |
| --- | --- |
| `api/v1` | HTTP router và DTO công khai |
| `core` | Cấu hình, xác thực, lỗi, giao dịch |
| `identity` | Hồ sơ, quyền và trạng thái tài khoản |
| `content` | Danh mục, phiên bản, câu hỏi, kiểm duyệt |
| `assessment` | Phiên, chọn câu, chấm và công bố kết quả |
| `diagnosis` | Rasch, EAP, chẩn đoán Bayes |
| `learning` | Lộ trình, nhiệm vụ, luyện tập và lịch sử |
| `agents` | LangGraph, công cụ, kiểm tra đầu ra và provider |
| `rag` | Nhập nguồn, truy xuất và embeddings |
| `operations` | Cấu hình, nhật ký, dữ liệu tổng hợp |

Module `operations/` đã tách `router.py`, `schemas.py`, `service.py` cho endpoint health
làm mẫu luồng HTTP → service → response. Chưa có truy cập DB nên không tạo repository
hoặc ORM model rỗng. Các module nghiệp vụ còn lại hiện chỉ có package marker;
chưa có thuật toán hoặc tích hợp.
Endpoint duy nhất được hiện thực là `GET /health` cho process liveness. Router `/v1`
chưa đăng ký endpoint nghiệp vụ.

Khi triển khai module: `router.py` nhận HTTP; `schemas.py` mô tả DTO;
`service.py` điều phối nghiệp vụ/giao dịch; `repository.py` truy cập DB;
`models.py` chứa model DB; `domain/` dành cho quy tắc/thuật toán thuần khi cần.
Router trung tâm chỉ ghép module. Không nhập router/FastAPI vào thuật toán domain.

`.env` được đọc theo working directory, vì vậy chạy uvicorn từ `backend/`.
Docker đặt working directory phù hợp. Không in hoặc trả về các trường cấu hình bí mật.

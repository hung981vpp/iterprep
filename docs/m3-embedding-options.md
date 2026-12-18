# Lựa chọn Embedding cho M3

Trạng thái **chờ owner chọn API, live NOT_RUN**. Đề xuất Qwen local đã được owner
loại bỏ. Chưa tải binary/model, cài inference, tạo credential hoặc gọi endpoint.

## Các API phù hợp để xem xét

| Ứng viên | Giá công bố / 1 triệu input tokens | Tích hợp |
| --- | --- | --- |
| OpenAI text-embedding-3-small | 0,02 USD | OPENAI_EMBEDDINGS_V1, STANDARD_V1; native 1536 chiều, hỗ trợ dimensions explicit |
| Voyage AI voyage-4-lite | 0,02 USD | Phải kiểm chứng tương thích wire/usage/schema và dimensions với adapter trước khi chọn |

Giá được xem ngày 18/12/2026, là thông tin công bố. Chi phí thực tế phụ thuộc
số token, billing và điều kiện tài khoản. Owner cần cấp ngân sách riêng cho
Embedding; trần 0,10 USD của Generation không cấp quyền gọi Embedding.
[Tài liệu OpenAI](https://developers.openai.com/api/docs/guides/embeddings),
[giá OpenAI](https://developers.openai.com/api/docs/models/text-embedding-3-small),
[giá Voyage](https://docs.voyageai.com/docs/pricing),
[contract Voyage](https://docs.voyageai.com/reference/embeddings-api).

OpenAI là đề xuất để tận dụng adapter hiện có. Cần owner chọn provider/model,
backend/data-use permission, auth, dimensions, dimensions mode và giới hạn phí
thực sự trước execution. Endpoint trực tiếp dự kiến https://api.openai.com/v1.
Giữ secret ngoài Git và tạo revision/credential mã hóa theo cơ chế hiện có.

## Phạm vi thử nhỏ sau khi được duyệt

SINGLE một chuỗi và BATCH hai chuỗi fixed synthetic; tổng hai call, concurrency 1,
30 giây/call, không retry hoặc đổi model. SINGLE/BATCH kiểm tra count/index,
model/dimension, float32 finite/nonzero, usage và citations metadata của registry.
Probe chưa xác nhận chất lượng retrieval hay tương đương semantic space.

Sau hai probe, ingestion/query trên corpus tám chunk và 12 query cần ngân sách
và permit riêng. Native dimensions phải được khai báo chính xác trong registry.
Đổi provider/model/dimensions/preprocessing tạo revision và index mới hoặc
verified equivalence theo hợp đồng đã có.

## Endpoint self-hosted trước đây

Hostname laptop-hwungg.taild9f745.ts.net hiện chuyển tới 127.0.0.1:20128 và Funnel
đang bật. Không có listener inference/model được xác minh tại cổng này. Endpoint
này giữ trạng thái chưa đủ điều kiện sử dụng. Không có thay đổi cấu hình mạng
trong M3. Phương án tự host có thể xem lại nếu owner chọn sau.

# Lựa chọn Embedding cho M3

Trạng thái **chuẩn bị dùng 9router sẵn có; live NOT_RUN**.
Owner chọn base URL https://laptop-hwungg.taild9f745.ts.net/v1 cho cả hai purpose. Owner chọn API
9router cho cả Generation và Embedding. Đề xuất Qwen local đã được loại bỏ, chưa có tải/cài/inference.

## Kết quả kiểm tra 9router local

Bản 0.5.128 đã cài có route /api/v1/embeddings, rewrite /v1/embeddings, handler
OpenRouter và một connection OpenRouter đang active. Kết quả này lấy từ package/
route manifest và SQLite read-only, chỉ project trường capability. Không đọc
key, OAuth token, email/tên tài khoản hoặc gọi model endpoint.

Nguồn public của 9router mô tả POST /v1/embeddings theo OpenAI shape, hỗ trợ
model prefix của các upstream. Handler Embedding trong bản local không có
adapter Codex; tài khoản chat Codex đang đăng nhập chưa chứng minh có quyền
Embedding. [Contract 9router](https://github.com/decolua/9router/blob/master/skills/9router-embeddings/SKILL.md)

Ứng viên có thể tận dụng connection OpenRouter hiện có là
openrouter/nvidia/llama-nemotron-embed-vl-1b-v2:free. Provider niêm yết miễn phí
và ghi rõ lưu input/output để cải thiện dịch vụ, chỉ dùng thử. Chỉ dữ liệu
synthetic public có thể được đề xuất ở lượt M3 này, cần owner chấp thuận điều
kiện data-use. Model/dimensions/availability và quyền thật qua connection này
chưa được kiểm chứng. [Thông tin provider](https://openrouter.ai/nvidia/llama-nemotron-embed-vl-1b-v2/providers)

Không suy free từ nhãn model để bỏ guard phí/quota. Phải pin đúng variant miễn
phí, kiểm tra router không fallback sang model/route trả phí, và chốt tối đa hai
call synthetic trước khi execution. Code router có logic thử account khác sau
lỗi, cần đối chiếu để giữ call-budget/không retry đúng phạm vi được cấp.
Không thay cấu hình 9router hoặc lấy upstream key ra khỏi router trong bước này.

Hostname laptop-hwungg.taild9f745.ts.net đang chuyển tới 127.0.0.1:20128 và
Funnel còn bật, cổng 20128 hiện chưa có listener. Cần operator xác nhận phương
án private HTTPS được phép trước khi dùng endpoint với IterPrep. Chưa start
9router hoặc đổi Serve/Funnel/ACL. Transport IterPrep giữ TLS, DNS pinning,
private peer grants và credential isolation hiện có.

## Các API độc lập nếu owner có quyền dùng

| Ứng viên | Giá công bố / 1 triệu input tokens | Tích hợp |
| --- | --- | --- |
| OpenAI text-embedding-3-small | 0,02 USD | OPENAI_EMBEDDINGS_V1, STANDARD_V1; native 1536 chiều |
| Voyage AI voyage-4-lite | 0,02 USD | Kiểm chứng wire/usage/schema/dimensions trước khi dùng adapter |

Giá xem ngày 18/12/2026. Các phương án này chưa được owner chọn/cấp credential.
Nguồn giá ở [OpenAI](https://developers.openai.com/api/docs/models/text-embedding-3-small)
và [Voyage](https://docs.voyageai.com/docs/pricing).

## Phạm vi thử nhỏ cần chốt

SINGLE một chuỗi và BATCH hai chuỗi fixed synthetic, tổng hai call, concurrency 1,
30 giây/call. Cần exact model/auth/dimensions/dimensions mode, quyền backend,
data-use và budget riêng cho Embedding. Phạm vi chi phí/quota phải được owner xác nhận riêng cho hai purpose qua
9router; ngân sách Xingchi trước đó không tự chuyển sang gateway mới. Hai probe dùng worker/runtime và adapter đã có.

Kiểm tra count/index, float32 finite/nonzero, usage_known và response. Registry
chỉ pin dimension sau khi xác minh. Ingest/query corpus tám chunk và 12 query
cần phạm vi riêng. Chưa có đo chất lượng retrieval hoặc semantic equivalence.
Đổi provider/model/dimensions/preprocessing tạo revision và index mới hoặc
verified equivalence theo hợp đồng đã có.

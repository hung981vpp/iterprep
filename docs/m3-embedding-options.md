# Embedding M3 — Cloudflare BGE-M3

Owner đã chọn **Cloudflare Workers AI BGE-M3** thay các ứng viên OpenRouter/Nemotron.
Generation tiếp tục dùng 9router, **NOT_RUN**. Embedding live **SINGLE/BATCH PASS**
theo đúng quyền hai probe synthetic ngày 18/12/2026; không có inference call mới
trong lần cập nhật tài liệu này.

## Cấu hình đã chọn

| Trường | Embedding | Generation |
| --- | --- | --- |
| Provider | Cloudflare Workers AI trực tiếp | 9router hiện có |
| Base URL | `https://api.cloudflare.com/client/v4/accounts/ACCOUNT_ID/ai/v1` | `https://laptop-hwungg.taild9f745.ts.net/v1` |
| Model | `@cf/baai/bge-m3` | `cx/gpt-6-luna`; owner chấp nhận thêm `cx/gpt-5.6-luna`, chưa tự chuyển hoặc fallback |
| Adapter/profile | OPENAI_EMBEDDINGS_V1 / STANDARD_V1 | OPENAI_RESPONSES_V1 / STANDARD_V1 |
| Auth | Bearer token Workers AI của đúng account | Bearer proxy key riêng, upstream account cần pin |
| Dimensions | 1024; cả ba vector SINGLE/BATCH đã được kiểm chứng thật | Không áp dụng |
| Dimensions mode | NATIVE, không gửi dimensions override | Không áp dụng |
| Encoding | float, kiểm tra float32 finite/nonzero hiện có | Strict structured output hiện có |

Thay ACCOUNT_ID bằng ID thực trước khi canonicalize/pin URL. Mỗi purpose dùng
credential, security/budget policy, permit, revision và usage độc lập. Không gửi
Cloudflare token tới 9router hoặc dùng R2 token cho Workers AI. Không cần thêm
gateway, Worker deployment, adapter mới hay migration.

## Chuẩn bị credential và quota

Owner báo Workers Free; Account ID và file token local đã được cung cấp.
File token có ACL chỉ current user + SYSTEM, đã được nạp qua envelope encryption
AES-256-GCM và destination-bound AAD cho đúng hai probe đã duyệt. Dashboard → Workers
AI → Use REST API → Create a Workers AI API Token. Quyền Workers AI Read và Edit,
Account Resources giới hạn đúng một account. Lưu token vào file local riêng:

```text
%LOCALAPPDATA%\IterPrep\secrets\cloudflare-workers-ai.key
```

Không đưa token vào chat, Git, lệnh shell hoặc log. Nạp qua cơ chế envelope
encryption/AAD hiện có trước khi admit job; không dùng token trực tiếp trong UI.
Account ID/credential giữ ngoài Git. Authentication đã thành công cho SINGLE/BATCH;
usage tổng trên Dashboard đã được owner cung cấp ảnh; billing vẫn chưa xác minh.

Workers Free có 10.000 Neurons/ngày, hết quota bị từ chối; Workers Paid có thể
tính phí vượt mức. Owner cần xác nhận đúng Workers Free và hạn mức còn lại trước
lượt thử. Không bật Paid, billing hoặc sử dụng vượt ngân sách để hoàn tất probe.

## Phạm vi đã duyệt và kết quả live

Owner đã duyệt đúng SINGLE một chuỗi và BATCH hai chuỗi fixed synthetic, tổng
hai call, tối đa 128 input tokens/call, concurrency 1, deadline 30 giây/call,
không retry/fallback, quota Free và ngân sách 0 USD. Đã dùng hết phạm vi này;
không được chạy lại hoặc mở rộng từ sự chấp thuận cũ.

| Probe | Native job | Vector nhận được | Adapter elapsed | Usage |
| --- | --- | --- | --- | --- |
| EMBEDDING_SINGLE | SUCCEEDED, 1 call | 1 × 1024 float32 finite/nonzero | 0,6756 giây | UNKNOWN |
| EMBEDDING_BATCH | SUCCEEDED, 1 call | 2 × 1024 float32 finite/nonzero | 0,8224 giây | UNKNOWN |

Execution source: `35577873a6119653dda6dc79fb6af94eb9ffd892`, ngày 18/12/2026
14:43:05–14:44:19 UTC. Native PostgreSQL riêng (24 migration), ba restricted
login TLS verify-full, signed policies/permit và worker/resolver thật. Hai job,
hai call ledger FINISHED, hai immutable receipts; replay receipt không phát
sinh call. Budget **REVOKED**, không có job chờ; provider vẫn **DRAFT**, không
promotion hoặc operation activation.

Cả hai response không có usage và provider request ID hợp lệ: giữ **usage UNKNOWN**,
không gán bằng zero hoặc bịa request ID. Không suy billing 0 USD chỉ từ gói Free
do owner báo hoặc từ vector thành công. **Billing chưa xác minh** bằng Dashboard.
Ảnh Dashboard do owner cung cấp hiển thị **0,03 / 10.000 Neurons dùng hôm nay**,
model `@cf/baai/bge-m3`, khoảng Last 24 hours, tooltip Dec 18 21:30 UTC+7. Còn
xấp xỉ 9.999,97 theo số đã làm tròn; timestamp tooltip là bucket biểu đồ, không
phải thời điểm từng call. Đây là model/account aggregate, không quy toàn bộ
hoặc chia đều cho hai probe. Ảnh không hiển thị identity account, trạng thái gói
hoặc invoice/charge; Workers Free vẫn là metadata owner xác nhận, **billing chưa
xác minh**. Không thay response usage UNKNOWN bằng con số Neurons Dashboard.

Ảnh gốc/hash và observation riêng lưu local tại
`tmp/m3-cloudflare-live-20261218/dashboard-evidence/`; không sửa biên bản live
gốc có trạng thái billing chưa xem lúc execution. Công cụ Dashboard helper lỗi
267, nên đối chiếu dựa trên screenshot owner, chưa trực tiếp đọc billing. Kiểm
tra Billing/Workers subscription tiếp theo chỉ READ ONLY; không cần inference.

Báo cáo gốc và hash vector/job/call giữ trong
`tmp/m3-cloudflare-live-20261218/acceptance-summary.json` (local ignored).
Sanitized manifest nằm tại `tmp/m3-cloudflare-live-20261218/sanitized/`.
Lỗi câu truy vấn đọc báo cáo local sau SINGLE đã được sửa theo schema hiện có;
SINGLE không bị chạy lại. Không chỉnh evidence gốc để che lỗi reporting.

Generation đề xuất PLAN một call và GENERATE một call, tối đa 4096 input tokens
gồm schema, 512 output tokens, concurrency 1, deadline 30 giây/call. Cần pin một
model và một upstream account được phép dùng backend, chốt quota/chi phí.
9router 0.5.128 hiện dùng Codex round-robin; fixed-account/no-retry chưa được
chứng minh, không thay account strategy toàn cục hoặc mặc định một client call
là một upstream call. Budget Xingchi trước đó không tự chuyển sang 9router.

## Tương thích và evidence

Chỉ mở rộng grammar model ID tại draft, signed permit và runtime spec để nhận
namespace `@cf/vendor/model`, tối đa 200 ký tự. URL canonicalization, DNS/TLS,
destination-bound credentials, schema/output và publication guards giữ nguyên.
Offline fixture kiểm tra cả SINGLE/BATCH 1024 chiều qua adapter hiện có, không
phải live compatibility evidence. Hai probe thật ở trên xác minh wire/dimensions
trong phạm vi nhỏ, chưa đánh giá chất lượng RAG thật.

Cloudflare model alias chưa chứng minh immutable weights revision. Returned
dimensions đã xác minh, usage UNKNOWN, semantic-space equivalence chưa được chứng minh; không tự reuse vector của
OpenRouter, Nemotron hoặc legacy index. Dùng workflow index/version hiện có sau
khi được phép; không tự reindex corpus. Corpus Python/Fresher và evidence M1/M2
giữ nguyên. Không dùng kết quả INSUFFICIENT M2 làm năng lực chính thức.

## Kiểm thử thực tế cho bản chuẩn bị Cloudflare

- 335 transport/unit regression PASS, bao gồm 50 case mới cho namespace, giới hạn
  model ID, draft/permit/runtime và wire SINGLE/BATCH với synthetic vector 1024.
- 33 configuration integration PASS trên PGlite, bao gồm registry/policy v2 và
  CREATE_PROVIDER qua tn_operations cho DRAFT; không bypass trigger hoặc giả
  live verification. Đây không phải native PostgreSQL concurrency.
- Ruff check/format PASS. Full CI theo exact HEAD PR mới, không suy từ PR #37.

## Nguồn đối chiếu ngày 18/12/2026

- [Cloudflare OpenAI compatibility](https://developers.cloudflare.com/workers-ai/configuration/open-ai-compatibility/).
- [Cloudflare BGE-M3](https://developers.cloudflare.com/workers-ai/models/bge-m3/).
- [BAAI BGE-M3, native 1024 dimensions](https://huggingface.co/BAAI/bge-m3).
- [Workers AI quota/pricing](https://developers.cloudflare.com/workers-ai/platform/pricing/).
- [Workers AI token/account setup](https://developers.cloudflare.com/workers-ai/get-started/rest-api/).

## Generation và retrieval kế tiếp

Generation chưa được cấp quyền execution. Đề xuất pin **`cx/gpt-5.6-luna`**,
đã được owner chấp nhận như lựa chọn thay thế; không cài fallback sang 6-luna.
Cần exact upstream account có quyền backend và data-use, no-retry/fallback
routing đã chứng minh, hạn mức/validity và cơ chế chặn chi phí. Metadata local
đối chiếu lại: 9router 0.5.128, catalog có gpt-5.6-luna, 14 Codex connection active,
strategy round-robin/sticky 1. Đây là cấu hình hiện có, chưa phải route M3 được
phép thực thi. Không in account identity hoặc upstream secrets. Proxy key M3 giữ inactive/deny-all cho tới khi đủ phạm vi được duyệt.
Không tự đổi chiến lược/account của các client khác hoặc tạo gateway mới.

Chỉ sau Generation PASS mới chuẩn bị nghiệm thu retrieval trên corpus Python/
Fresher **6 nguồn, 8 chunk**. Phải lập scope execution riêng cho embedding chunk
và query, tổng call/input budget, activation/provenance và expected citations/
no-source cases bằng workflow đã có. Hai probe ở trên không cấp quyền ingest,
query corpus hoặc reindex. Không dùng M2 INSUFFICIENT làm năng lực chính thức.

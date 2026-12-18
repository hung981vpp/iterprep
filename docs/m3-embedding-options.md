# Embedding M3 — Cloudflare BGE-M3

Owner đã chọn **Cloudflare Workers AI BGE-M3** thay các ứng viên OpenRouter/Nemotron.
Generation tiếp tục dùng 9router. Trạng thái live của cả hai purpose: **NOT_RUN**.
Không gọi provider hoặc thay đổi cấu hình Cloud trong bước chuẩn bị.

## Cấu hình đã chọn

| Trường | Embedding | Generation |
| --- | --- | --- |
| Provider | Cloudflare Workers AI trực tiếp | 9router hiện có |
| Base URL | `https://api.cloudflare.com/client/v4/accounts/ACCOUNT_ID/ai/v1` | `https://laptop-hwungg.taild9f745.ts.net/v1` |
| Model | `@cf/baai/bge-m3` | `cx/gpt-6-luna`; owner chấp nhận thêm `cx/gpt-5.6-luna`, chưa tự chuyển hoặc fallback |
| Adapter/profile | OPENAI_EMBEDDINGS_V1 / STANDARD_V1 | OPENAI_RESPONSES_V1 / STANDARD_V1 |
| Auth | Bearer token Workers AI của đúng account | Bearer proxy key riêng, upstream account cần pin |
| Dimensions | 1024 theo BAAI; phải kiểm chứng response thật | Không áp dụng |
| Dimensions mode | NATIVE, không gửi dimensions override | Không áp dụng |
| Encoding | float, kiểm tra float32 finite/nonzero hiện có | Strict structured output hiện có |

Thay ACCOUNT_ID bằng ID thực trước khi canonicalize/pin URL. Mỗi purpose dùng
credential, security/budget policy, permit, revision và usage độc lập. Không gửi
Cloudflare token tới 9router hoặc dùng R2 token cho Workers AI. Không cần thêm
gateway, Worker deployment, adapter mới hay migration.

## Chuẩn bị credential và quota

Owner báo Workers Free; Account ID và file token local đã được cung cấp.
File token đã kiểm tra tồn tại/không rỗng, ACL chỉ current user + SYSTEM; chưa
đọc hoặc sử dụng token gọi API. Dashboard → Workers
AI → Use REST API → Create a Workers AI API Token. Quyền Workers AI Read và Edit,
Account Resources giới hạn đúng một account. Lưu token vào file local riêng:

```text
%LOCALAPPDATA%\IterPrep\secrets\cloudflare-workers-ai.key
```

Không đưa token vào chat, Git, lệnh shell hoặc log. Nạp qua cơ chế envelope
encryption/AAD hiện có trước khi admit job; không dùng token trực tiếp trong UI.
Account ID được lưu trong cấu hình local ngoài Git; chưa xác minh authentication
hoặc quota thực tế của account bằng request có token.

Workers Free có 10.000 Neurons/ngày, hết quota bị từ chối; Workers Paid có thể
tính phí vượt mức. Owner cần xác nhận đúng Workers Free và hạn mức còn lại trước
lượt thử. Không bật Paid, billing hoặc sử dụng vượt ngân sách để hoàn tất probe.

## Phạm vi execution chờ owner duyệt

Embedding đề xuất SINGLE một chuỗi và BATCH hai chuỗi fixed synthetic, tổng
hai call, tối đa 128 input tokens/call, concurrency 1, deadline 30 giây/call,
không retry/fallback. Ngân sách đề xuất 0 USD trên Free; chưa có quyền execution.
Model selection và token creation không thay thế quyền gọi thật.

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
phải Cloudflare compatibility hoặc đánh giá chất lượng RAG thật.

Cloudflare model alias chưa chứng minh immutable weights revision. Chưa xác
minh returned dimensions/usage và semantic space; không tự reuse vector của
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

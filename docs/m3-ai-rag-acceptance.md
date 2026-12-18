# M3 — AI Agent 9router và RAG Cloudflare BGE-M3

Trạng thái **Embedding live SINGLE/BATCH PASS; Generation và retrieval BGE-M3 thật NOT_RUN**. Owner chọn
9router cho Generation, Cloudflare Workers AI `@cf/baai/bge-m3` cho Embedding.
Tái sử dụng provider runtime, LangGraph, RAG và worker hiện có.
[Exact configuration và credential setup](m3-embedding-options.md).

PR #37 đã merge tại `827db6844904c4105dca2406071721ef666ff7db`,
[main Checks 50310993707](https://github.com/hung981vpp/iterprep/actions/runs/50310993707)
PASS; deployment SKIPPED. 9router đang chạy, private Tailscale HTTPS đã xác minh
TLS 1.3/hostname/peer. Funnel tắt. Proxy key M3 riêng đang inactive/deny-all.
Metadata trước/sau và 15 evidence M1/M2 được giữ trong tmp local.

Generation giữ `cx/gpt-6-luna`; owner chấp nhận `cx/gpt-5.6-luna` như lựa chọn
thay thế. Cả hai có trong catalog local, chưa xác minh capability/quyền backend
thật và không tự fallback. Cloudflare SINGLE/BATCH đã chạy đúng hai call owner duyệt, 3 vector 1024 chiều;
usage UNKNOWN; ảnh Dashboard owner cho thấy 0,03/10.000 Neurons, billing vẫn
chưa xác minh. Budget REVOKED, provider DRAFT.
[Biên bản và giới hạn live](m3-embedding-options.md). Không có quyền chạy lại probe.

Phần kiểm tra 9router bên dưới là snapshot trước PR #37, không thay trạng thái
provider/live hiện hành ở trên.

PR #36 đã merge tại `619f1dab2f072fa12e92eac6f424daaebe000d1f`.
[Main Checks 50303539394](https://github.com/hung981vpp/iterprep/actions/runs/50303539394)
PASS 16/16, local main fast-forward. Mười lăm evidence M1/M2 được pin trước merge
và giữ nguyên SHA-256. Kết quả M2 vẫn INSUFFICIENT, chưa dùng làm năng lực chính
thức hoặc evidence cho personalized plan.

## Phương án hiện hành — 9router nguyên bản và vòng học độc lập

Owner chốt API Responses hiện có của 9router tại private HTTPS
`https://laptop-hwungg.taild9f745.ts.net/v1`, model **`cx/gpt-5.6-luna`**,
load balancing trên account pool đủ quyền. Không cài patch gateway đã chuẩn bị,
không tạo gateway/adapter/migration mới. PLAN và GENERATE vẫn **NOT_RUN** cho đến
khi xác nhận quyền backend của upstream và chi phí/quota thực tế của pool.
Quyền 0,10 USD cũ của Xingchi không được chuyển sang 9router.

Phía IterPrep giữ nguyên một lần dispatch, deadline và structured validation.
Gateway nguyên bản có thể retry/failover nội bộ và có thể bỏ giới hạn
`max_output_tokens`; một request vào gateway **không chứng minh** chỉ có một
invocation upstream hoặc output tối đa 512 token. Owner chấp nhận các giới hạn
kỹ thuật này; không được báo chúng là giới hạn upstream đã được cưỡng chế.
Không tự fallback model hoặc impersonate client. Chưa bật proxy key để execution.

Embedding live SINGLE/BATCH đã PASS trước đây; usage UNKNOWN, billing chưa xác
minh, budget REVOKED, provider DRAFT. Không chạy lại Embedding. Corpus/retrieval
và vòng học được kiểm chứng độc lập bằng fixture rõ nhãn, không dùng kết quả M2
INSUFFICIENT như năng lực chính thức. [Kết quả vòng học M3](m3-learning-loop.md).
Các phần dưới giữ lịch sử các proposal và kết quả trước quyết định này.

## 9router đã kiểm tra bằng metadata read-only

Bản local 0.5.128 có Responses và Embeddings routes cùng rewrite /v1. Có Codex
OAuth và OpenRouter connection active, chưa có combo đã lưu. Package có model
candidate cx/gpt-6-luna; điều này chưa xác nhận quyền truy cập hoặc strict schema
thật. Handler Embedding có OpenRouter, chưa tìm thấy adapter Codex cho Embedding.

Endpoint owner chọn hiện resolve về 100.88.17.26 và Tailscale proxy tới
127.0.0.1:20128. Cổng này không có listener tại lúc kiểm tra. Funnel đang bật,
chưa có thay đổi hoặc start 9router. Chưa đọc key/token/email/tên tài khoản;
chỉ lấy projection capability và routing. Strategy Codex có account round-robin,
cần chốt no-retry/account routing cho lượt thử giới hạn.

Generation đề xuất OPENAI_RESPONSES_V1 / STANDARD_V1. Embedding đề xuất
OPENAI_EMBEDDINGS_V1 / STANDARD_V1 với registry/dimensions tường minh. Mỗi purpose
có revision, credential binding, permit và usage riêng dù cùng gateway.
[Phát hiện và lựa chọn Embedding](m3-embedding-options.md).

## Thay đổi code tối thiểu cho endpoint đã chọn

PrivateEndpoint trước M3 chỉ cho purpose EMBEDDING, nên Generation bị chặn.
M3 thêm GENERATION vào trường purpose của exact signed grant hiện có. Không có
migration hoặc registry mới. Chưa tạo grant/policy/credential thật.

Hai purpose cần grant riêng. Canonical URL, purpose và exact peer set phải khớp
trong mọi pinned/admission/current security policy. Grant Embedding không cấp
quyền Generation. Denied networks, public-only defaults, TLS/hostname, DNS pinning,
actual peer, pre-decryption và INSPECT/finalization withdrawal checks còn nguyên.

Regression lặp cả hai purpose cho missing/wrong-purpose/changed/withdrawn grants,
denied peers và in-flight rejection. Linux no-egress socket fixture kiểm tra
TLS/Host/SNI và mixed DNS cho cả Generation và Embedding. Required CI được đối
chiếu theo exact HEAD Draft PR #37. [Transport contract](ai-provider-transport.md).

## Phạm vi gọi thật đang chốt

| Purpose | Đề xuất để owner xác nhận trước execution |
| --- | --- |
| Generation | PLAN 1 call + GENERATE 1 call, input tối đa 4096 tokens/call gồm schema, output 512, concurrency 1, deadline 30 giây/call |
| Embedding | Cloudflare BGE-M3 SINGLE 1 + BATCH 1 đã PASS, 1024 chiều; đúng 2 call, không retry; usage UNKNOWN, billing chưa xác minh, budget REVOKED, provider DRAFT |
| Dữ liệu | Fixed synthetic-only, không hồ sơ learner hoặc ngân hàng thật |
| Retry/fallback | Không tự retry, đổi model, đổi account hoặc dùng client impersonation |
| Chi phí/quota | Cần xác nhận riêng theo upstream 9router và cơ chế giới hạn thật |

Quyền 0,10 USD và file xingchi-probe.key trước đây chỉ gắn Xingchi, không tự chuyển
sang gateway mới. Ngân sách/quyền upstream và file key 9router đang chờ xác nhận.
Code permit chặn call/unit/deadline, chưa thực thi currency cap. Usage UNKNOWN
không được tính bằng zero hoặc tự retry.

Capture offline trước khi đổi gateway đã tính cả instructions, input và schema,
PLAN 1797 bytes / GENERATE 2892 bytes. Schema hashes vẫn là
3c273edcbc3bccaf3f751cdca09e8392be74e5322a6942f3cf9c0271f4f7d53f và
d2a4274b2fc04f2d974df1e5910c15016cc511e8d17f3f68fe7c1634502f5382.
Bytes chưa chứng minh số token model. Exporter A6 và capture cũ giữ làm evidence
chuẩn bị, không phải pin 9router hoặc bằng chứng execution.

Sau khi đủ quyền, dùng keyring AES-256-GCM, signed SECURITY/BUDGET, exact provider
revision/credential/permit và validity phủ deadline trên DB local. API dùng
tn_operations_api, operator dùng tn_ai_policy_operator_api, worker dùng
tn_provider_admin_worker_api với TLS verify-full. Không cần ACTIVE AI operation
config hoặc assessment giả để admit provider tests.

Admit từng job qua POST /v1/admin/ai/provider-versions/{id}/tests với key ổn định.
Generation worker chỉ chạy khi có quyền riêng; Embedding worker đã hoàn tất
hai probe được duyệt. Không chạy lại lệnh này để lặp probe đã dùng hết quota.

```powershell
python scripts/provider_worker.py --allow-live-provider-cost --batch-size 1 --concurrency 1
```

## Corpus Backend Python/Fresher

[Corpus M3](../research/fixtures/m3-backend-python/README.md) có sáu ghi chú gốc
về Python, OOP, SQL, HTTP, API và security. Metadata giữ skill code hiện có,
source version/identity, SHA-256, nguồn tham khảo và
AI_AUTHORED_SYNTHETIC_DEVELOPMENT / UNREVIEWED. Tổng 6362 bytes tạo tám chunk
bằng ChunkPolicy m3-chars-v1, 900 ký tự/overlap 100.

Có 12 query/source ground truth và hai negative query. Source hash, ordinal,
locator và chunk UUID deterministic PASS. Chưa ingest/release corpus hoặc đo
retrieval thật. Track này là FRESHER; goal M1/M2 vẫn INTERN. Khi ingest cần lookup
UUID skill/framework từ DB cô lập và review/activation theo workflow có sẵn.

## Kết quả thực tế

| Kiểm tra | Kết quả |
| --- | --- |
| Provider acceptance unit/gates | 22 PASS |
| Guarded activation và AI/RAG integration | 54 PASS |
| Toàn bộ transport/private runtime với hai purpose | 237 PASS |
| Corpus source hash / chunk identity | 6 source / 8 chunk PASS |
| Evaluation fake, 6 labeled queries | Recall@k 1,0; MRR 1,0; no-source PASS |
| Fake structured/source-reference valid | 0,75 / 0,75 trên bốn case cố ý valid/invalid |
| Fake generation validation pass | 0,25 trên bốn case đó |
| Fallback / failed | 5/7 / 1/7 trên bảy case chèn lỗi |
| Provider live / corpus retrieval chất lượng thật | NOT_RUN |

Evaluation hiện có chạy hai lượt, deterministic output khớp từng byte,
SHA-256 77c581ba180fe99b7f93c9d743305da8da21b10279cbc08be8b9d5ef7fee7a50.
Timing tách riêng. Fake metrics xác nhận paths và không đánh giá chất lượng AI.
Fixture có retry để thử lỗi, không cấp quyền live retry. Guarded TEST activation
không tạo LIVE_COMPATIBILITY hoặc operational promotion giả.

Evidence nằm trong tmp/m3-development, report/manifest/JUnit được allowlist.
Nghiệm thu AI/RAG thật đang chờ model/key/quota, quyền backend/data-use của
upstream, no-retry route, signed policy refs và endpoint private được operator
cho phép. Ingest/query corpus và generation có citations cần phạm vi chi phí
riêng sau probes. Đề xuất Qwen local đã bị loại bỏ, chưa tải/cài model.

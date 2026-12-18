# M3 — AI Agent và RAG

Trạng thái **chuẩn bị và kiểm thử offline PASS; live NOT_RUN**. PR #36 được owner
nghiệm thu và merge tại `619f1dab2f072fa12e92eac6f424daaebe000d1f`.
[Main Checks 50303539394](https://github.com/hung981vpp/iterprep/actions/runs/50303539394)
PASS. Local main được fast-forward. Evidence M1/M2 được pin trước merge và giữ
nguyên; goal M1 và kết quả INSUFFICIENT M2 chưa được dùng làm năng lực chính thức.

## Quyết định hiện hành — 9router cho Generation và Embedding

Owner đã chọn dùng 9router cho cả hai purpose. Generation giữ adapter đề xuất
OPENAI_RESPONSES_V1 / STANDARD_V1. Owner đã chỉ định base URL https://laptop-hwungg.taild9f745.ts.net/v1. Model/key và
ngân sách chính thức đang chốt theo upstream. Bản 9router local có Responses route và candidate
cx/gpt-6-luna trong package, chưa có request xác nhận model access/schema thật.
Không suy quyền dùng backend độc lập từ việc OAuth connection đang active.

Bản local hiện có Codex OAuth và OpenRouter connection, không có combo đã lưu.
Strategy Codex có account round-robin; cần chốt route/account và không retry
trước hai probe giới hạn. Chưa sửa 9router hoặc trích upstream secret.
Credential proxy sẽ được lưu qua encryption/AAD purpose binding hiện có.
Generation và Embedding có provider revision/permit/usage riêng dù cùng gateway.

DNS read-only của hostname đã chọn hiện trả đúng 100.88.17.26. Trước M3,
private endpoint contract chỉ cho EMBEDDING. M3 thêm GENERATION vào trường purpose
của grant đã ký hiện có để hỗ trợ gateway owner chọn. Không có policy/credential
hoặc grant thật được tạo. Hai purpose cần grant riêng, đúng canonical URL và exact
peer set trong mọi pinned/admission/current policy. Grant Embedding không cấp
quyền Generation. Denied networks, DNS/peer/TLS, pre-decrypt và withdrawal checks
vẫn áp dụng. Không có migration hoặc cơ chế quyền mới.

Regression lặp cả hai purpose cho missing/wrong-purpose/changed/withdrawn grants,
denied peers và in-flight finalization. Linux no-egress socket fixture kiểm tra
TLS/Host/SNI và mixed DNS cho cả hai. URL thật không được gọi trong các test.
Funnel hiện có và server 9router chưa được thay đổi/khởi chạy.

Đề xuất giữ PLAN 1 call + GENERATE 1 call, 4096 input tokens gồm schema, output
512 tokens, concurrency 1 và 30 giây/call. Chi phí/quota cần chốt lại theo route
9router và upstream; quyền 0,10 USD trước đây chỉ gắn Xingchi. Chưa gọi discovery
API hoặc provider. Bộ nội dung thử và các kiểm thử offline tiếp tục dùng được.

## Phạm vi Xingchi trước đây — đã dừng theo quyết định 9router

| Tham số | Giá trị |
| --- | --- |
| Endpoint/model | https://api.xingchiapi.com/v1 / gpt-6-luna |
| Adapter/profile | OPENAI_RESPONSES_V1 / XINGCHI_RESPONSES_V1 |
| Probe | PLAN 1 call, GENERATE 1 call |
| Tổng call | Tối đa 2 |
| Input | Tối đa 4096 tokens/call, gồm schema |
| Output | Tối đa 512 tokens/call |
| Concurrency/deadline | 1 / 30 giây mỗi call |
| Tổng phí | 0,10 USD, tức 10 minor units USD cho cả hai call |
| Dữ liệu | Fixed synthetic-only; không hồ sơ learner hoặc ngân hàng thật |
| Retry/fallback/model switch/client impersonation | Không được cấp quyền |
| Credential path | %LOCALAPPDATA%/IterPrep/secrets/xingchi-probe.key |

Owner yêu cầu chỉ execution sau khi xác minh quyền backend độc lập cho đúng
model/auth profile, điều kiện data-use và cơ chế chặn vượt phí thực sự.

Kiểm tra hiện tại chưa tìm được tài liệu công khai đủ để xác nhận các điều kiện
Xingchi trên. Trang chủ public không cung cấp bằng chứng hợp đồng hoặc hard cap.
Chưa gọi /models, /responses hoặc các probe bổ sung. File credential chưa có ở
vị trí được chỉ định tại thời điểm kiểm tra, chỉ kiểm tra tồn tại, không đọc key.

Profile được duyệt trong code yêu cầu vendor credential cho header
x-openai-actor-authorization; Bearer tùy chế độ đã chốt. Một file .key chưa xác
định được secret là vendor hay bearer. Cần provider xác nhận cách dùng được phép;
không tự điền header client-only từ ví dụ cấu hình công cụ khác.

CallBudget và SQL permit hiện có chặn số call/unit/deadline. Chúng chưa thực thi
currency cap. Phải có hard cap ở provider hoặc tài khoản prepay biệt lập không
auto-topup/overdraft được xác minh cho tổng 0,10 USD. Usage UNKNOWN vẫn tiêu hao
quyền call, dừng lượt thử, không tự retry hoặc suy chi phí bằng zero.

## Kiểm tra payload offline trước khi đổi gateway

Đã dùng đúng adapter để capture request với synthetic credential và recording
transport, không mở socket provider. Bao gồm instructions, input và strict schema.

| Probe | Wire bytes | Schema SHA-256 |
| --- | --- | --- |
| PLAN | 1797 | 3c273edcbc3bccaf3f751cdca09e8392be74e5322a6942f3cf9c0271f4f7d53f |
| GENERATE | 2892 | d2a4274b2fc04f2d974df1e5910c15016cc511e8d17f3f68fe7c1634502f5382 |

Input hash của hai probe là
`8a7e5a1c8f74cbfd0fdc09a70eebafc467e7ddb2b04049dfbc9a45e8da73c8fc`.
Số bytes chưa chứng minh token count của gpt-6-luna. Cần tokenizer đúng model
hoặc input-token ceiling phía provider trước khi execution. Payload output giữ
512 tokens. Truncation là kết quả FAIL, không tự tăng limit.

Exporter A6 hiện có vẫn ghi ứng viên Xingchi, nên output cũ được giữ như evidence
chuẩn bị lịch sử. Nó không phải pin hoặc cấu hình 9router đã được owner chọn.
Lệnh chỉ chuẩn bị schema/input hashes offline, không đọc .env/DB/credentials.
Mỗi lần dùng output directory mới để bảo toàn evidence.

```powershell
python scripts/prepare_provider_acceptance.py --output tmp/m3-development/provider-preparation-next
```

## Cấu hình và worker được tái sử dụng

Sau khi chốt đúng endpoint/model/upstream 9router và quyền execution, dùng keyring AES-256-GCM và signed SECURITY /
BUDGET registries hiện có trong môi trường local được phép. Exact immutable
provider/credential/candidate phải được bind với permit hai call, actor,
environment và validity window phủ deadline. Không cần ACTIVE operation config
để admit provider test, nên không cần tạo kết quả đo chính thức giả.

API Admin dùng tn_operations_api; operator policy import dùng
tn_ai_policy_operator_api; worker dùng tn_provider_admin_worker_api. Cả ba là
login riêng, capability hạn quyền và TLS verify-full theo conventions hiện có.
Không lấy DSN Cloud hoặc tmp/staging.env để dựng môi trường M3.

Tạo provider DRAFT qua ConfigurationService/API hiện có sau khi xác định đúng
credential/auth, lưu secret mã hóa. Operator import signed policies qua
scripts/ai_policy_operator.py. Admit từng job qua
POST /v1/admin/ai/provider-versions/{id}/tests với Idempotency-Key, permit,
reservation và deadline đúng phạm vi. Chỉ queue một probe mỗi lần, kiểm tra
usage-known/terminal evidence rồi mới admit probe thứ hai nếu còn quyền.

Worker single tick hiện có, **chưa chạy live** trong M3.

```powershell
python scripts/provider_worker.py --allow-live-provider-cost --batch-size 1 --concurrency 1
```

Endpoint, worker và resolver giữ preflight, lease, policy/revocation, quota,
DNS/TLS, redaction và finalize guards đã được nghiệm thu. Không cần cơ chế quản
trị provider mới. Kết quả operational activation vẫn phụ thuộc evidence thật.
Hai probe Generation chưa cấp quyền ingest/query embedding hoặc sinh plan cho
learner. Kết quả M2 INSUFFICIENT tiếp tục làm personalization chưa sẵn sàng.

## Nội dung cho Backend Python/Fresher

[Corpus M3](../research/fixtures/m3-backend-python/README.md) có sáu ghi chú gốc
về Python, OOP, SQL, HTTP, API và security. Mỗi file có skill code hiện có,
source identity/version, hash, nguồn tham khảo và nhãn
AI_AUTHORED_SYNTHETIC_DEVELOPMENT / UNREVIEWED. Tổng 6362 bytes, tạo tám chunk
bằng ChunkPolicy m3-chars-v1 của backend, 900 ký tự/overlap 100.

Có 12 query cùng source ground truth và hai negative query. Hash/ordinal/locator/
UUID chunk deterministic đều PASS. Chưa ingest corpus vào operational source
hoặc đánh giá semantic retrieval thật. Track này là FRESHER; goal M1/M2 vẫn INTERN.
Khi ingest, lookup skill/framework UUID từ DB cô lập, không tự đổi goal để khớp
fixture hoặc tạo framework thật. Review nội dung và source activation giữ luồng
Expert hiện có. Dữ liệu RAG tham khảo được xử lý là untrusted data.

Owner hiện có 9router, đã xác minh route Embeddings và connection OpenRouter
qua metadata local. Model/auth/dimensions/data-use/quota live vẫn chưa chốt. Xem
[các lựa chọn đã đối chiếu](m3-embedding-options.md). Đề xuất Qwen local đã bị
owner loại bỏ; không có tải/cài/inference. Endpoint Tailscale cũ giữ NOT_RUN.

## Bằng chứng offline

Dùng nguyên research/evaluation/ai_rag_evaluation.py, fake provider và PGlite
cô lập. Hai lần chạy deterministic-results.json giống từng byte, SHA-256
`77c581ba180fe99b7f93c9d743305da8da21b10279cbc08be8b9d5ef7fee7a50`.
Timing riêng phụ thuộc môi trường. Fixture evaluation đã có chính sách retry
để test lỗi; chính sách đó không được dùng để vượt hai live call owner cho phép.

| Kiểm tra | Kết quả thực tế |
| --- | --- |
| Provider acceptance unit/gates hiện có | 22 PASS |
| Guarded provider activation và AI/RAG integration | 54 PASS |
| Toàn bộ transport và private runtime sau mở purpose Generation | 237 PASS |
| Retrieval fixture | 6 labeled queries, Recall@k 1,0 và MRR 1,0 |
| No-source query fixture | PASS |
| Schema/source-reference validity | 0,75 / 0,75 trên bốn output fake được chủ động thiết kế valid/invalid |
| Generated content qua validation | 0,25 trên bốn case đó |
| Fallback/failed rate | 5/7 và 1/7 trên bảy case chủ động chèn lỗi |
| Corpus hash/chunk/citation identity | 6 source / 8 chunk PASS |
| Provider live, corpus retrieval chất lượng thật | NOT_RUN |

Các tỷ lệ fake xác nhận test paths, không ước lượng chất lượng AI hoặc embeddings
thật. Test bao gồm invalid schema/key, unknown source citation, timeout, quota,
no-source, guarded TEST activation và từ chối synthetic operational promotion.
Evidence ở tmp/m3-development, chỉ allowlist report/manifest/JUnit được chia sẻ.

## Điều kiện còn thiếu để gọi thật

Cần chốt quyền backend/auth/data-use của upstream 9router, model, quota/phí,
khả năng giữ no-retry/account routing trong lượt thử,
credential riêng đúng vai trò, giới hạn input token được kiểm chứng, actor/
validity window và signed policy/permit refs trên DB local. 9router cho cả hai purpose cần chốt base URL, model, credential,
route/account và ngân sách riêng. Connection OpenRouter hiện có là ứng viên, chưa chứng minh live capability. Sau khi owner xác nhận phạm vi mới, chạy đúng hai probe
Generation; phần corpus retrieval/generation có scope chi phí
riêng dựa trên kết quả probe.

M3 hiện hoàn thành phần chuẩn bị, thay đổi tối thiểu cho grant Generation và
offline regression. Required CI lấy theo exact HEAD Draft PR #37, gồm Linux
no-egress TLS và full backend/native PostgreSQL regression. Nghiệm thu AI/RAG thật
còn chờ các điều kiện trên. Chưa dùng năng lực chưa công bố làm evidence AI.

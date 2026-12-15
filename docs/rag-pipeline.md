# RAG source pipeline — Phase 8

Chỉ text/plain và text/markdown UTF-8 có usage/license evidence do expert cung cấp.
Không crawl/fetch URL, không parser PDF chưa kiểm chứng hoặc import bank có bản quyền.
Source URL là provenance HTTPS không credentials; không arbitrary learner object key/URL.

## Ingestion / activation

`POST /v1/knowledge/sources` expert-only với Idempotency-Key. Nhận title/origin URI/license/
usage evidence, explicit skill/framework/level/technology scopes, text, content type và
versioned ChunkPolicy(size_chars/overlap_chars). Chunk size/overlap **không có production
default**; char offsets deterministic, không tuyên bố tương đương token sizes CX-06.
Maximum text 1m chars, bytes 2MB và 128 chunks; parser/size/type/checksum guards trước embed.
Framework PUBLISHED và skill membership được kiểm. Không learner ingestion.

```mermaid
stateDiagram-v2
  [*] --> MetadataReserved: receipt + private media identity
  MetadataReserved --> PROCESSING: verified private upload + fenced processing lease
  PROCESSING --> READY: all embeddings / chunks / manifest committed atomically
  PROCESSING --> FAILED: parser / storage / embedding / SQL failure
  FAILED --> PROCESSING: same request retry, expired lease if needed
  READY --> ACTIVE: explicit expert activation after manifest validation
  ACTIVE --> RETIRED: irreversible withdrawal
```

Prepare receipt/media metadata trong transaction ngắn, upload private object ngoài transaction,
claim source processing token/lease, parse/chunk/embed ngoài transaction, commit all chunks +
READY cùng transaction. Failure không để ACTIVE hoặc một nửa chunk mới. Same key/body retry
reuse source/media IDs; key khác body conflict. PROCESSING lease còn hạn không bị chiếm.
Expired source lease có thể retry cùng receipt/body; chunk IDs deterministic theo source ID,
chunk-policy version/ordinal/text_hash; unique ordinal/model là bảo vệ bổ sung, không nhân bản.
Ingestion được xử lý bounded trong expert HTTP call; 202 trả resource ID/state READY khi xong,
không giả vờ có source-worker daemon. RAG activation là thao tác riêng, không tự kích hoạt.

Raw-byte checksum cho object/source; parse chuẩn hóa CRLF/CR thành LF, locator `chars:start-end`
trên normalized text, text_hash từ UTF-8 của chunk. Chunk ordinal/model/count và manifest hash
được kiểm lại khi activation. Active/retired source/chunks/media provenance không bị ghi đè;
muốn sửa nội dung phải tạo version/source ingestion mới. Current HTTP ingestion tạo source_key
mới/version 1; source-version replacement UI/API chưa làm, không ghi lại history version cũ.

## R2 abstraction

`rag/storage.py` gồm protocol, MemoryStorage test và boto3 S3-compatible R2 adapter. Chỉ endpoint
R2 HTTPS explicit và region auto; không tạo bucket hoặc đổi account. Object key server-generated
`sources/{expert-owner}/{media-id}`, private mặc định, không public ACL. Conditional create
If-None-Match=* ngăn overwrite; retry kiểm lại bytes đã có. Verify owner metadata, purpose SOURCE,
READY, size/type/SHA; bounded read và đóng streaming body. Không presigned source URL cho learner.
Credentials SecretStr/environment, không Git/log/DTO. [R2 S3 compatibility](https://developers.cloudflare.com/r2/api/s3/api/)
đã đối chiếu; adapter thực **NOT_RUN** với Cloudflare, MemoryStorage/SDK stub chỉ là test.

Expert ingestion embedding được ghi usage trong processing_meta và bị giới hạn kích thước/call.
Window AI job quota không được quảng cáo là quota tiền tệ cho mọi ingestion. Vận hành live cần
operator source-ingestion budget/cadence và theo dõi provider billing; chưa có window cost ledger
riêng cho expert ingestion. Không chạy ingestion live trong bàn giao này.

## Retrieval

`Retrieval.retrieve(owner,context,skill,query,policy)` embed query ngoài DB transaction rồi
query cosine pgvector với exact embedding registry ID/model/dimension, ACTIVE source, source_skills,
technology và explicit framework/level scopes. Framework ID đã pin bao hàm career role/version,
không cho learner tự chọn scope/model/top-k/relevance. Registry immutable; vector count/index/
dimension/finite/nonzero và chunk text_hash được kiểm. Không trộn models hoặc tự chọn threshold.

Top-k và min_similarity từ accepted versioned operation policy. SQL order cosine distance rồi
chunk UUID ổn định. Vector cột untyped hiện có dùng được nhiều dimension nhưng query filter model
và DB dimension trigger phải đồng thời đúng. Chưa tạo HNSW index cho model/dimension production
chưa được chọn; hiện exact scan, cần benchmark/index migration riêng khi có bank lớn thực.

Internal result: chunk ID, source version, locator, text_hash, similarity, model ID, text, title,
origin/license/checksum provenance. Raw text không trả qua learner endpoint hoặc public trace.
Không có row qua filter/threshold -> no_relevant_sources; DB/provider/config/hash error là lỗi
riêng, không bịa citation. Low relevance không được “nâng điểm” hoặc đổi threshold tự động.

## Withdrawal / use-time validity

Source version UPDATE/DELETE lấy exclusive advisory fence `(247,8)` qua trigger. Finalizer lấy
shared source fence trước shared assessment evidence fence `(247,5)`, prerequisite fence `(247,1)`
và run row lock. Không giữ fence lúc gọi provider. Finalize kiểm source vẫn ACTIVE, ID/hash/locator/
model/checksum trùng retrieval snapshot trước atomic result/candidate/source-links commit.

Nếu withdrawal commit trước finalization fence: kết quả FAILED/source_withdrawn, không candidate.
Nếu finalize giữ shared fence trước: withdrawal chờ result commit; immutable historical result
không bị sửa. GET sau withdrawal giữ status/history nhưng withhold result và trả reason
source_withdrawn. Không cấp practice hoặc coi nguồn retired còn hợp lệ; cần draft/version mới.
Native PostgreSQL test kiểm cả hai interleavings có pg_blocking_pids, không suy từ thread ngẫu nhiên.

## Bảo mật và hạn chế

Source ingestion/activation expert-only từ DB, không suy role từ metadata. tn_rag có source/media
writes đúng phạm vi; tn_agents chỉ ACTIVE source read và narrow predicate/sink functions, không
đọc bank answer keys hoặc sửa kết quả đo. Source URI không được tự tải nên không mở SSRF pipeline.
Retrieved text luôn untrusted DATA; không LLM tool execution. “License note” là ghi nhận trách nhiệm
expert, không phải công cụ xác minh quyền tác giả tự động. Semantic grounding/copyright/near-duplicate
cần review thật; hash không chứng minh tất cả. Xem [validation](ai-validation.md).


## A4 derived indexes

[A4](rag-derived-indexes.md) adds separate immutable derived vectors over existing
chunk IDs and preserves the legacy path. Exact semantic/corpus provenance, explicit
IDENTITY equivalence and full coverage are required. Managed ingestion needs no ACTIVE
learner-AI config. Source withdrawal invalidates usability without deleting citations.
Operational activation remains A6-gated.

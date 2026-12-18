# Corpus thử M3 — Backend Python/Fresher

Sáu ghi chú tự biên soạn cho phần mềm thử nghiệm, 6.362 bytes, chưa được chuyên
gia review hoặc release cho learner. Metadata và SHA-256 trong manifest.json.
Đường dẫn là tương đối với thư mục này, identity source ổn định theo version.

| Kỹ năng repo | File |
| --- | --- |
| python_core | python-core.md |
| python_oop | python-oop.md |
| sql_relational | sql-relational.md |
| http_rest | http-rest.md |
| backend_api | backend-api.md |
| auth_security | auth-security.md |

Các code dùng mapping đã có, không tạo kỹ năng/framework hoặc sửa goal M1.
SourceInput khi ingest sẽ gắn UUID skill/framework được lookup từ database cô
lập. Repo code và UUID vận hành là hai lớp identity khác nhau. Corpus nhắm tới
FRESHER, trong khi goal nghiệm thu M1/M2 hiện là INTERN.

ChunkPolicy m3-chars-v1, 900 ký tự, overlap 100 tạo 8 chunk bằng pipeline backend
hiện có. Mười hai query có source đối chứng phục vụ Recall@k/MRR sau khi Embedding
được duyệt và chạy thật. Hai negative query dùng để quan sát no-source/relevance,
chưa có ngưỡng similarity production được suy từ fixture.

Mỗi file có nguồn đối chiếu public, diễn giải và ví dụ gốc. Không phân phối bản
sao nội dung trang tham khảo hoặc câu hỏi/đáp án Muse. Attribution/provenance ghi
AI_AUTHORED_SYNTHETIC_DEVELOPMENT và UNREVIEWED, không mang ý nghĩa chứng nhận.

Dùng chunk_text/ChunkPolicy hiện có để chuẩn bị. Ingest/build/query embedding và
generation có thể tạo inference/provider calls, cần phạm vi được duyệt riêng.
Hai probe Generation và ngân sách 0,10 USD hiện chưa bao gồm corpus này.

Xem [bàn giao M3](../../../docs/m3-ai-rag-acceptance.md) và
[lựa chọn Embedding](../../../docs/m3-embedding-options.md).

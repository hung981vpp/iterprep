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

Module `operations/` có `GET /health` cho process liveness. Module `identity/`
đã có xác minh Supabase access token bằng JWKS và `GET /v1/me` trả thông tin
tài khoản từ database sau xác minh phiên. Router → dependency Auth → service →
AccountRepository → PostgreSQL/RLS → DTO.
`Principal` là danh tính đã xác minh dùng lại cho các API cần phiên.
Đã có repository Identity, psycopg/pool, transaction context theo user và login DB
riêng `tn_identity_api`. API career trong `content/` cung cấp projection danh mục
đã công bố và mục tiêu nghề nghiệp, sử dụng login/capability Learning riêng.
Chưa có thuật toán đánh giá, luyện tập hay AI.

API Content authoring đã có 16 thao tác tại `/v1/admin/content`: danh mục công nghệ,
kỹ năng, khung DRAFT/version/revision, clone, publication-check, publish và retire.
Admin quản lý nháp; chỉ expert hiện hành công bố. Xem [hợp đồng Content](../docs/content-api.md).

Xem [hợp đồng API, cấu hình và giới hạn xác minh](../docs/backend-api.md).
Swagger `/docs` có nút Authorize cho Supabase user access token.
`SUPABASE_URL` đủ để tải khóa xác minh JWT. `/v1/me` cần thêm `DATABASE_URL` của
login Identity; tên, trạng thái khóa và quyền lấy từ DB mỗi request. Email/avatar
vẫn là thông tin hiển thị từ JWT, không dùng làm quyền quản trị. API trả 403 khi
khóa/thiếu hồ sơ, 503 nếu chưa cấu hình DB hoặc DB không sẵn sàng.

Sau khi CLI link project và migration đã qua, từ gốc repo:

```powershell
backend/.venv/Scripts/python.exe scripts/provision_identity_db.py
backend/.venv/Scripts/python.exe scripts/provision_identity_db.py --module learning
backend/.venv/Scripts/python.exe scripts/provision_identity_db.py --module content
```

Script tạo mật khẩu ngẫu nhiên và chỉ lưu vào `.env` ignored, không hiện credential
hoặc đổi mật khẩu login đã provision. `DATABASE_URL` hiện đã được cấu hình trên
máy này; `LEARNING_DATABASE_URL` dùng `tn_learning_api`, `CONTENT_DATABASE_URL` dùng
`tn_content_api`, không hoán đổi login/capability.
Mỗi pool có tối đa 4 connection, transaction-local role/user, timeout 5 giây;
TLS verify-full với CA public Supabase được đóng gói cùng app.

Khi triển khai module: `router.py` nhận HTTP; `schemas.py` mô tả DTO;
`service.py` điều phối nghiệp vụ/giao dịch; `repository.py` truy cập DB;
`models.py` chứa model DB; `domain/` dành cho quy tắc/thuật toán thuần khi cần.
Router trung tâm chỉ ghép module. Không nhập router/FastAPI vào thuật toán domain.

`.env` được đọc theo working directory, vì vậy chạy uvicorn từ `backend/`.
Docker đặt working directory phù hợp. Không in hoặc trả về các trường cấu hình bí mật.

Kiểm thử SQL repository trong `tests/integration/` chạy trên PostgreSQL/PGlite tạm:
cài `npm ci --ignore-scripts --prefix supabase/checks` từ gốc repo trước `pytest`.
CI cài dependency này bắt buộc; máy chưa cài sẽ báo skip rõ ràng. Bridge chỉ dùng
stdio, không mở cổng mạng, không có credential hoặc dữ liệu Cloud.


## Phase 8 opt-in AI/RAG

Install the verified SDK closure with `python -m pip install -e '.[dev]' -c requirements-ai.lock`.
New restricted pools use AGENTS_DATABASE_URL / RAG_DATABASE_URL (tn_agents_api / tn_rag_api,
TLS verify-full); credentials are provisioned separately, never by the migration or this task.
OPENAI_API_KEY and R2_ENDPOINT/R2_BUCKET/R2_ACCESS_KEY/R2_SECRET_KEY remain server-only.
No default production model/embedding/threshold/budget is installed: an accepted versioned
operation_configs.settings.ai_agent and compatible registry are required. Source processing
is expert-only; activation is explicit. AI job APIs are owner-only; no worker HTTP endpoint.

The CLI `python ../scripts/ai_worker.py --owner <trusted-owner> --allow-live-provider-cost`
executes at most one owner-scoped bounded job and requires real budget authorization. It does
not create a daemon or imply permission for a live call. Plan output remains DRAFT/internal;
new questions remain unreviewed candidates, not automatically practice/assessment ready.
Read [AI Agent](../docs/ai-agent.md), [job lifecycle/quota/migration rollback](../docs/ai-job-lifecycle.md)
and [handoff](../docs/phase8-handoff.md). CI uses deterministic fake providers only.

# Database IterPrep

Supabase Cloud project `yfckoueypahwxajjhqmb`, PostgreSQL 17.12, Singapore.
FastAPI là cổng nghiệp vụ. Flutter chỉ dùng Supabase trực tiếp cho Auth và đọc
hồ sơ cá nhân theo policy cho phép. `app_private` không expose qua Data API.
Ảnh/tài liệu nằm ở Cloudflare R2, không dùng Supabase Storage cho file ứng dụng.

## Phạm vi schema

33 bảng: 1 bảng trong `public`, 32 bảng trong `app_private`. Bao phủ từ điển dữ
liệu System Design v1.0 mục 6, thêm bảng hỗ trợ để chuẩn hóa công nghệ, nguồn,
model embedding và metadata file. Các quyết định/giá trị còn mở CX-01–09 không
được seed thành số liệu đo đã kiểm định.

| Nhóm | Bảng | Ràng buộc chính |
| --- | --- | --- |
| Identity | `public.profiles`, `user_roles` | FK Auth, chỉ cấp learner tự động, trạng thái tài khoản, chặn admin cuối và audit quyền |
| Danh mục | `career_roles`, `technologies`, `skills`, `skill_prerequisites` | Code duy nhất, DAG tiên quyết, danh mục công nghệ chuẩn hóa |
| Khung/mục tiêu | `frameworks`, `framework_skills`, `learner_goals` | Phiên bản/tổ hợp duy nhất, một published, kỹ năng đóng băng, một mục tiêu hiện tại |
| Nội dung | `question_versions`, `question_reviews`, `question_parameters`, `question_sources` | Option ID/nội dung không trùng, một đáp án thuộc options, family ổn định, nhật ký duyệt, tham số đóng băng |
| Cấu hình đo | `assessment_configs` | Nháp/published/retired, schema cấu hình tối thiểu, expert approval, prior và weights tổng 1 |
| Đánh giá | `assessments`, `assessment_candidates`, `assessment_items`, `assessment_skill_states`, `skill_results` | Một phiên mở, composite FK câu/tham số, snapshot scope, permutation option, chốt trả lời một lần, kết quả append-only |
| Học tập | `learning_plans`, `learning_tasks`, `practice_items`, `question_exposures` | Một plan active, thứ tự task, provenance, hoàn thành task tách kết quả, ghi tiếp xúc cùng lúc cấp câu |
| Nguồn/RAG | `source_versions`, `source_skills`, `source_chunks`, `embedding_models` | Nguồn có quyền sử dụng và phiên bản, active có chunks, vector đúng chiều/model, không sửa nguồn đã active |
| File | `media_objects` | R2 object key duy nhất, MIME/size/checksum, source luôn private, không lưu signed URL |
| AI | `ai_runs` | Deadline, lease/fence, trạng thái, provenance, giữ chỗ ngân sách nguyên tử theo user/toàn hệ thống |
| Vận hành | `question_reports`, `audit_events`, `request_receipts`, `operation_configs` | FK exposure-owner, audit append-only, idempotency key + hash, cấu hình version/một active |

Các FK nghiệp vụ có index hỗ trợ. History/exposure/queue có index phục vụ truy vấn.
Chưa tạo HNSW vì ngân hàng nguồn đang rỗng; ưu tiên exact vector search có lọc.

`source_skills` thay mảng UUID `source_versions.skill_ids` trong tài liệu bằng
quan hệ có FK. `media_object_id` thay đường dẫn lưu trữ tùy ý bằng metadata R2.
`embedding_models` giữ cố định provider/model/dimensions/config cho mỗi ID; vector
không có typmod toàn bảng nhưng trigger bắt buộc đúng số chiều model và norm > 0.
Registry bất biến, nên đổi model/chiều phải tạo ID mới, không so sánh vector khác model.
Không tự chọn model embedding hoặc số chiều production khi chưa có quyết định.

## Quyền truy cập

Mọi bảng bật RLS. PUBLIC/anon/authenticated/service_role không có quyền vào
`app_private` hoặc gọi helper private. Policy client của `public.profiles` chỉ
SELECT hồ sơ ACTIVE của chính người dùng; không INSERT/UPDATE/DELETE/TRUNCATE.

| Capability DB role | Trách nhiệm |
| --- | --- |
| `tn_identity` | Hồ sơ chính mình, sửa tên và metadata avatar theo quyền |
| `tn_content` | Expert quản lý nội dung/duyệt; admin quản lý taxonomy/nháp/retire, công bố khung vẫn cần expert |
| `tn_assessment` | Phiên/snapshot/posterior/đáp án/kết quả của chính learner |
| `tn_learning` | Mục tiêu, plan/task/practice, chỉ đọc kết quả đã công bố |
| `tn_agents` | Job AI và dữ liệu học tập được phép, không ghi bảng đánh giá |
| `tn_rag` | Worker nguồn/chunks theo expert context |
| `tn_operations` | Admin quản lý trạng thái/quyền/cấu hình và đọc audit |

Các capability role này là NOLOGIN/NOBYPASSRLS, không sở hữu bảng. Đã provision
ba login `tn_identity_api`, `tn_learning_api`, `tn_content_api` riêng, mỗi login
NOINHERIT/NOBYPASSRLS, chỉ SET được capability tương ứng;
không được ADMIN OPTION hoặc kế thừa các module khác. Password ngẫu nhiên được
lưu trong `.env` ignored; backend kiểm tra capability và flags của connection
trước khi sử dụng. Không dùng `postgres`/CLI token/service-role cho runtime.

Migration `20261208113054` thêm revision, approved_by (FK có index) và approval_note
vào frameworks. Bản mới bắt đầu ở DRAFT; công bố cần expert hiện tại, taxonomy active,
ít nhất một kỹ năng và timestamp của DB. Sửa nháp tăng revision, định danh/tác giả
không đổi; PUBLISHED/RETIRED đóng băng nội dung và thông tin duyệt. Tên/ý nghĩa
taxonomy từng được công bố cũng không đổi sau retirement. API mô tả tại
[Content API](content-api.md); publication-check không thay thế assessment readiness.

Khi nối FastAPI, dùng connection có capability tương ứng module. Sau xác minh JWT,
trong mỗi transaction đặt `request.jwt.claim.sub` bằng `set_config(..., true)`.
Không nhận user ID chưa xác minh từ request và không để user điều khiển SQL hoặc
connection. Không dùng session-level setting với connection pool. Thu hồi quyền/
khóa tài khoản được đọc qua profile/grant hiện hành, không dựa vào user_metadata.
AI job phải giữ nguyên context chủ sở hữu khi worker thực thi.

Migration `optimize_module_policies` dùng helper private đọc cùng context thay
`auth.uid()` trong backend vì custom role không được USAGE schema Auth do Supabase
quản lý. Policy client vẫn giữ `auth.uid()`. Helper không cấp EXECUTE cho client.
Migration đã áp dụng trên Cloud và smoke rollback đã qua. Client policy vẫn giữ
nguyên cách đọc hồ sơ ACTIVE, backend có thể đọc trạng thái LOCKED của chính user
để trả HTTP 403. Lock/revoke lấy dữ liệu DB ở mỗi request, không cache quyền dài hạn.

## Nhất quán và audit

Kết quả chỉ commit cùng phiên COMPLETED và đủ result cho các skill snapshot.
Phiên CANCELLED không được công bố result. Item ANSWERED/VOID và result không
được sửa lại; correction/ảnh hưởng phải đi qua audit và phiên bản/chính sách riêng.
Câu AI cần nguồn ACTIVE trước PRACTICE_READY và cần CALIBRATED để vào assessment.
Tham số PROVISIONAL chỉ đi với chế độ EXPLORATORY.

Khung/cấu hình/nguồn đã công bố giữ nội dung bất biến. Câu đã duyệt/được dùng giữ
nội dung; muốn sửa tạo version mới. Rút câu/nguồn không ghi lại lịch sử kết quả.
Candidate chỉ thêm trước khi đã cấp item đầu tiên, không thay sau đó. Dịch vụ mở
phiên phải tạo snapshot + cấp item đầu trong một transaction để khóa tập ứng viên
ngay lúc mở. Ràng buộc này không thay việc kiểm tra readiness đầy đủ tại service.

Quyền/trạng thái tài khoản và các thay đổi quan trọng có trigger audit cùng TX;
audit chỉ giữ định danh/trạng thái, không copy đề, đáp án, prompt, token hoặc email.
Review append-only đồng thời cập nhật trạng thái câu. Last-admin và DAG có advisory
lock; API chỉnh đồ thị phải lấy cùng lock `(247,1)` trước thao tác nhiều cạnh.

AI reservation hiện giới hạn tổng ngân sách **đang giữ chỗ** của QUEUED/RUNNING,
không phải hạn mức chi tiêu tháng. Job terminal không giữ ngân sách đang chạy.
Service phải kiểm soát usage thực tế theo kỳ, CAS theo lease_token, retry/deadline
và làm sạch dữ liệu prompt trước khi gọi provider. Chưa có lịch retention tự động.

## Kiểm thử và triển khai

```powershell
npm ci --prefix supabase/checks --ignore-scripts
npm test --prefix supabase/checks
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 migration list --linked
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 db query --linked --file supabase/verification/full-schema.sql
powershell -ExecutionPolicy Bypass -File scripts/supabase.ps1 db advisors --linked --type all
```

44 test PGlite + pgvector thực thi toàn bộ migration trong database tạm, không dùng regex
để giả lập SQL. Test có fixture ghi rõ `fixture-only`; không seed lên Cloud.
`runtime-rollback.sql` dành cho admin kiểm thử Cloud: tạo identity tạm, thử trigger,
RLS và role backend rồi **ROLLBACK toàn bộ**. Không tách file hoặc đổi thành COMMIT.
SET role tạm cho postgres trong test cũng được rollback. Smoke này đã qua trên
Cloud, gồm profile LOCKED chỉ đọc được qua role backend, không đọc được qua client.
Connection pool Identity đã thử đọc dữ liệu Cloud thật và xác nhận role/user context
không rò sau commit/rollback. HTTP `/v1/me` qua Cloud repository đã trả 200 với
override danh tính đã xác minh; chưa phải request từ access token mobile thật.

## Giới hạn còn thuộc tầng ứng dụng

Schema không đồng nghĩa API/thuật toán đã hoàn tất. FastAPI đã xác minh JWT và nối
profile/status/roles qua PostgreSQL/RLS. Catalog/goals API đã dùng login Learning
riêng, khóa theo user và receipt/audit trong cùng transaction; Flutter có adapter,
chưa thử đường truyền bằng token thiết bị thật. Migration `20261208103839` tạo
login NOLOGIN ban đầu; provision riêng lưu mật khẩu trong `.env` ignored. Tám
migration local/remote đã khớp, không thêm dữ liệu framework/công nghệ giả. Content
đã có login và API quản lý khung; `content-rollback.sql` qua Cloud rồi rollback
toàn bộ fixture cùng quyền SET ROLE tạm.
Rasch/EAP/Bayes/GACAT, schema chi tiết của thresholds/diagnosis/task criteria,
kiểm tra đủ ngân hàng trước publish, lease CAS ở worker, sanitization, rate limit,
retention/backup restore và kiểm thử concurrency/tải qua nhiều connection vẫn cần
triển khai cùng các service tương ứng. Không có seed câu hỏi, kết quả hay ngưỡng giả.
Không công bố config/khung đo production trước khi chuyên gia xác nhận.

## Danh mục onboarding ban đầu — 10/12/2026

Đã bổ sung dữ liệu thật theo yêu cầu: 10 công nghệ, 42 kỹ năng và 20 khung DRAFT
bao phủ năm vị trí, mỗi hướng có Intern/Fresher. Nháp chưa có framework_skills;
đề xuất kỹ năng lưu trong manifest và audit, chưa tự đặt ngưỡng/trọng số hoặc công bố.
Xem [danh mục và cách duyệt](onboarding-catalog.md). Schema/migration không thay đổi.

## Migration Question Bank v0.3 — chỉ cục bộ

`20261210032224_question_bank_authoring.sql` chưa áp dụng Supabase Cloud. Sau migration,
schema local có 34 bảng private và một bảng public profiles; mọi bảng nghiệp vụ bật RLS.
Hai bảng mới `question_import_batches` / `question_import_items` append-only lưu hash,
phiên bản, provenance và receipt, không có quyền cho anon/authenticated/service_role.
Content capability chỉ nhận quyền cần thiết. Các runtime login hiện hành được giữ nguyên.

Question có revision, metadata và data_scope; các dòng cũ mặc định OPERATIONAL. AI nội bộ
vẫn cần FK ai_run, external AI cần FK batch và bắt buộc RESEARCH. Trigger assessment
chặn research ngay cả khi có parameter; import không tạo IRT hay review. Trigger review
kiểm tra expert hiện hành, revision/trạng thái, xác nhận bool JSON và đóng băng nguồn
trong lúc duyệt. Approval/retirement và lịch sử được kiểm thử transaction/rollback.

Nguồn hỗ trợ bibliography URL song song source chunk. `question_sources` đổi primary key
thành UUID `id` và giữ UNIQUE(question_version_id, chunk_id), chunk trở thành nullable
cho URL. Insert dùng tên cột và join chunk cũ tương thích; công cụ introspect primary key
phải cập nhật. Không thêm URL vào tiêu chí active RAG chunk. Cần review migration/backup
trước một lần triển khai riêng; không dùng trạng thái kiểm thử local để suy ra Cloud đã đổi.

45 test SQL/invariant/RLS chạy thật trên PostgreSQL/PGlite + pgvector đã qua; backend có
kiểm thử repository/import transaction bổ sung. Chưa đo concurrency nhiều connection hoặc
chạy migration này trên hosted PostgreSQL. Chi tiết ở [question-bank-api.md](question-bank-api.md).

### Receipt nguồn Muse v0.3.2 — chỉ cục bộ

Migration `20261210044136_question_import_source_payload.sql` thêm JSONB source_payload
nullable vào question_import_items hiện có; số bảng và các role/grant không đổi.
Receipt tiếp tục append-only và RLS, lưu nguồn AI và metadata content_version/history
nguyên trạng, không suy diễn missing thành null/version gói. Receipt cũ giữ NULL;
không backfill dữ liệu không còn nguồn. Test migration/replay cũ và 45 invariant/RLS
đã qua, chưa áp Cloud. Xem [chi tiết tiếp nhận](question-bank-muse-v032.md).

## Assessment Service — Phase 5, chỉ migration local

`20261210064940_assessment_service_access.sql` không thêm bảng/cột, tái sử dụng
assessments/configs/candidates/items/skill_states/results/exposures/receipts/audit.
Tạo tn_assessment_api NOLOGIN, chỉ SET tn_assessment, không BYPASSRLS/inherit hoặc
quyền ghi result cho module khác. Runtime dùng pool riêng/TLS verify-full.

Hai trigger a_exposure_owner_lock trên assessment_items/practice_items lấy advisory
lock theo owner trước validation/record exposure để bảo vệ issuance liên module.
Assessment Service lấy cùng lock sau owner goal lock, trước session/item. Candidate
snapshot và result immutability, owner RLS, count/result deferred invariants giữ nguyên.
State posterior serialized và boundary diagnostics dùng diagnosis_state hiện có; không
tạo bảng diagnosis trùng. Snapshot config đầy đủ nằm trong scope_snapshot bất biến.

[Service docs](assessment-service.md) giải thích nhu cầu, quyền, transaction và phương
án rollback. Chưa áp dụng Cloud hoặc provision LOGIN/password. PostgreSQL native
trong CI dùng DB disposable riêng; không dùng service_role cho API hoặc mở rộng
quyền để test PASS. Native fixture bootstrap roles là stub Supabase trong DB cô lập.


## Phase 5 final review: scale-link và withdrawal guards

Migration 20261210073504 không thêm bảng/cột hay backfill scale. Versioned scale-link
attestations nằm trong assessment_configs.settings immutable; framework publication
chưa đồng nghĩa đủ điều kiện đo. Guard mới kiểm tra link khi publish config; result
MET/BELOW mới cần snapshot link khớp exact framework/config scale. Dữ liệu cũ giữ nguyên.
Statement BEFORE UPDATE/DELETE trên q/parameter lấy evidence fence exclusive; Assessment
Service giữ shared trước mọi mutation tới commit. Không cấp UPDATE q/parameter cho
tn_assessment. GET dùng read-only repeatable snapshot. [Chi tiết/rollback](assessment-service.md).

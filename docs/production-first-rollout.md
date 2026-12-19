# Triển khai IterPrep hiện có — Production First

Quyết định owner ngày 19/12/2026: hoàn tất PR #41 rồi chuyển sang sử dụng thật trên
Supabase/VPS hiện có. Tài liệu này thay thứ tự ưu tiên của roadmap cũ; không thay
security guard, migration history, calibration hoặc quyền truy cập. Không thêm
staging, gateway, provider adapter hoặc hệ thống quản trị.

## Hiện trạng đã kiểm tra

| Phần | Kết quả và giới hạn |
| --- | --- |
| Source | PR #41 exact `8e6c717c77c8c2d613ffc59c734e615fca7a0a3c`, Checks 16/16 SUCCESS; merge `7155ae05a81fc5dabd25abbf9f26ff2768d6d4be`; main Checks 50461636371 PASS, publication 50462166582 PASS, CD SKIPPED |
| Repository/CD | Repository private. `ITERPREP_CD_ENABLED` không được đặt khi kiểm tra; giữ CD tắt, rollout thủ công bằng script hiện có |
| Cloud | Project `yfckoueypahwxajjhqmb`, PostgreSQL 17.12, vector 0.8.2, pgcrypto 1.3. Ba login Identity/Learning/Content kết nối TLS verify-full, restricted flags và SELECT rỗng của module PASS; không đọc hồ sơ/nội dung/đáp án |
| Login | Assessment/Agents/RAG/Maintenance hiện NOLOGIN; Operations/Provider Worker/Policy Operator chưa tồn tại. Không thay role, password hoặc grants trong lần kiểm tra |
| Schema | Đã xác minh registry bằng credential postgres được owner đặt lại: đúng 18 migration đầu, sáu version sau chưa apply. Không tạo role hoặc sửa history; ba runtime login vẫn dùng mật khẩu cũ, role/membership khớp mốc trước reset |
| VPS | VPS cũ đã bỏ. VPS mới Ubuntu 24.04.5/amd64, 2 vCPU, RAM 3812 MiB, root 29 GiB; SSH key hoạt động. Docker 29.1.3/Compose 2.40.3 từ Ubuntu repository; runtime mới chạy image main, container healthy và /health HTTP 200, chỉ bind 127.0.0.1:8000. Sau khi owner cho phép đích cụ thể, đã nạp đúng ba DSN Identity/Learning/Content; restricted/TLS/module checks 3/3 PASS. Chưa cấu hình các module mới/provider hoặc nghiệm thu đăng nhập nghiệp vụ thật |
| Backup/recovery | Backup full database bằng pg_dump 17.12 + shared snapshot, roles không chứa password; mã hóa age ngoài Git. Restore kiểm chứng trên PG17.12/vector0.8.2/Vault0.3.2 trong container tạm network=none, no published ports, tmpfs. Hai container tạm đã dọn; không dựng staging |
| Embedding | BGE-M3 SINGLE/BATCH đã live PASS đúng hai call; usage UNKNOWN, billing chưa xác minh, budget REVOKED, provider DRAFT. Không chạy lại probe |
| Generation | 9router nguyên bản, `cx/gpt-5.6-luna`, account pool. Quyền backend upstream và ngân sách/quota còn cần xác nhận; không cài patch hoặc giả mạo client |
| Nội dung/measurement | Dry-run gói Muse riêng tư bằng importer hiện tại PASS: 72 câu/48 family, không mở DB; vẫn là ứng viên RESEARCH, UNREVIEWED, IRT null. M2 INSUFFICIENT và corpus sáu nguồn/tám chunk test không phải evidence đo/nội dung đã được chuyên gia chấp nhận |

Image main đã pull đúng `sha256:15c74bb4bb77dc029c0492dcafdc88efa5ec670ae51e50a2844d3b6566a4a78a`,
RepoDigest/source label/linux-amd64 khớp receipt. Token GHCR chỉ qua stdin và Docker
config tạm đã dọn. Chỉ Compose, receipt và hai script deploy/module-check được chuyển
lên VPS; hash khớp source main. Bước bootstrap ban đầu không chuyển Cloud credentials;
sau đó owner cho phép chuyển riêng ba runtime DSN như biên bản bên dưới.

Metadata kiểm tra local được giữ ở `tmp/production-first/`, không chứa credential
hoặc business rows. Biên bản và ZIP M1/M2/M3/Gate I/C-R cũ giữ nguyên.

## Blocker thật và phần vẫn làm được

| Blocker | Ảnh hưởng | Việc cần làm tối thiểu |
| --- | --- | --- |
| Runtime lõi đã kết nối Cloud | Không còn là blocker của Identity/Learning/Content | Owner đã xác nhận chuyển đúng ba DSN; cập nhật nguyên tử .env600 và recreate cùng image PASS, restricted login/TLS/module probes 3/3 PASS; backup cấu hình cũ còn nguyên |
| Backup đã phục hồi được | Không còn là blocker cho bước chuẩn bị tiếp theo | Giữ archive/manifest và recovery key riêng; refresh backup gần cửa sổ migration nếu dữ liệu đã thay đổi. Không coi bản backup cũ là snapshot tại thời điểm rollout |
| CLI/schema-history atomicity và owner authority | Sáu pending migration chưa được phép chạy mù | Áp dụng đúng remediation đã chứng minh trong C-R, chọn một runner với TLS verify-full, kiểm tra quyền chuyển owner; không chạy lại cả nghiên cứu synthetic |
| Login/module/schema thiếu | Assessment/AI/Admin mới chưa hoạt động đầy đủ | Apply migration theo thứ tự, provision đúng login cần dùng; không cấp superuser/BYPASSRLS cho runtime |
| Auth/client operational readiness | HTTPS đã sẵn sàng; đăng nhập và business API chưa nghiệm thu | API/Admin đã trỏ VPS và có TLS hợp lệ. Admin release 43/43 file SHA khớp build; API health 200, CORS đúng Admin origin, origin khác bị chặn, /me anonymous 401. Cần kết nối runtime DB và kiểm callback/role bằng tài khoản thật; giữ nguyên root/assets |
| Quyền/quota provider và vận hành worker chưa hoàn tất | Chưa gọi Generation/index thật | Xác nhận quyền upstream, chi phí/quota có thể thực thi; import policy/config đã có, provision credential mã hóa, chạy worker bounded |
| Nội dung và measurement evidence chưa hợp lệ | Chặn phát hành nội dung/đo chính thức liên quan | Expert review thật, nguồn có quyền sử dụng; scale/framework/parameters đúng điều kiện. Không calibration giả hoặc công bố dựa trên fixture |

Auth/goal, đọc danh mục và review nội dung có thể vận hành trước AI. AI provider
chưa sẵn sàng không được khiến API lõi bắt buộc có OPENAI_API_KEY. Không hiển thị
plan/điểm giả để lấp phần chưa sẵn sàng. Nếu chưa có assessment đủ điều kiện,
personalized PLAN tiếp tục bị readiness chặn; không dùng kết quả M2 để vượt qua.

## Backup/restore thực tế ngày 19/12/2026

- Destination riêng ngoài repository: `E:/IterPrep-Backups/`, archive mã hóa bằng
  age v1.4.0; khóa ở local secrets với ACL owner/SYSTEM, không gửi lên VPS/Git.
- `database.dump.age`: 841.940 bytes; `roles.sql.age`: 13.202 bytes. Export và
  encryption exit 0; giải mã/hash plaintext khớp. File gốc được giữ nguyên.
- Snapshot gồm 78 bảng và 18 history versions. Restore **78/78 aggregate table
  counts**, **18/18 version/name/statements hashes**, extension versions và **9/9
  nhóm catalog** khớp hoàn toàn với snapshot. Functions 69, tables 36, indexes 130,
  columns 313, constraints 275, policies 99, column grants 17, triggers 87,
  identities 15; zero mismatch sau khi dùng cùng search_path=pg_catalog.
- Ba role runtime được kiểm SELECT rỗng trên database restore; không đưa Cloud
  password vào container. Đây là kiểm quyền/schema, không phải kiểm phục hồi mật khẩu.
  Role dump cố ý không chứa password; custody credential hiện có giữ riêng.
- Restore thử đầu với bootstrap role khác thất bại tại GRANTED BY supabase_admin.
  Lần tiếp theo dùng bootstrap supabase_admin đúng bối cảnh, chỉ bỏ CREATE ROLE
  trùng của bootstrap role trong bản replay; giữ nguyên toàn bộ GRANT và archive.
  Biên bản lỗi gốc và mọi lần đối chiếu được giữ, không sửa fixture để che mismatch.
- Container restore dùng PG17.12/vector0.8.2/Vault0.3.2, network none, không port,
  data/tmpfs; không chạy API/worker/provider. Hai container thử đã xóa sau nghiệm thu.
- R2 object bytes, mật khẩu custom role, Auth project settings và khóa ứng dụng không
  được suy là đã nằm trong database dump. Vault không có row khi backup. Restore này
  không chứng minh OAuth/email trên project mới, hoặc cho phép restore đè Cloud.
- Backup/migration authority đã có (postgres NOSUPERUSER, CREATEROLE), nhưng sáu
  pending migration vẫn **NOT_RUN**. Không thay dữ liệu/grants/login trên Cloud
  ngoài thao tác password postgres do chính owner thực hiện trước đó.

## Kết nối ba module runtime — owner-authorized

Owner xác nhận rõ nguồn `tmp/staging.env`, đúng ba trường `DATABASE_URL`,
`LEARNING_DATABASE_URL`, `CONTENT_DATABASE_URL` và đích `.env` tại VPS mới.
Không chuyển toàn bộ file, credential postgres, service-role hoặc khóa AI.

- SSH `StrictHostKeyChecking=yes`, allowlist và project/login từng DSN được xác minh.
- Giữ byte của mọi biến môi trường khác; `.env` và bản trước cập nhật đều quyền 600.
  Bản rollback được giữ trong `.deploy-state/`; dùng cùng deployment lock hiện có.
- Recreate cùng image digest đã publish, giữ Compose nguyên trạng; không pull/build,
  đổi Caddy hoặc mở cổng 8000 ra public.
- API healthy và HTTPS `/health` 200. Ba module kiểm session_user/capability đúng,
  không superuser/BYPASSRLS/CREATEROLE/CREATEDB/INHERIT hoặc role thừa; TLS verify-full,
  READ ONLY, SELECT rỗng và ROLLBACK đều PASS từ chính container API trên VPS.
- Admin HTTPS vẫn 200. Không coi kiểm tra kết nối là nghiệm thu `/me` bằng tài khoản
  thật, role Admin/Expert hoặc end-to-end học tập.
- Thao tác có nhánh khôi phục file env và API cũ nếu health/module probe thất bại.
  Không cần chạy nhánh rollback trong lần này vì tất cả postflight PASS; không
  tuyên bố đã fault-inject rollback production.
- Chưa chạy sáu migration Cloud, provision login, đổi mật khẩu runtime hoặc gọi provider.
  Lần bị automatic approval review chặn trước đó chưa thực thi; lần này chỉ tiến
  hành sau xác nhận nguồn/đích/allowlist cụ thể của owner.

## Backup và migration

1. Xác minh lại đúng project/database, metadata thay đổi từ preflight đã duyệt và
   actor migration hợp lệ. Không dùng runtime credential để nâng quyền. Phần kiểm
   tra cũ không đổi được tái sử dụng; chỉ kiểm tra drift cần cho rollout thực tế.
2. Chốt cửa sổ ngắn không ghi dữ liệu, dừng worker nếu có. Export nhất quán schema,
   data và history, bao gồm Auth cần phục hồi và app_private/public; kiểm kê vai trò,
   memberships, ownership/RLS/ACL. Không coi dump mặc định đã bao gồm Auth.
3. Mã hóa backup ngoài repository, giới hạn ACL, giữ SHA-256 và bản sao tách biệt.
   Mật khẩu custom login và keyring ứng dụng giữ riêng; role dump không thay thế
   credential custody. R2 object bytes không nằm trong database backup; giữ nguyên
   object và metadata, không bật xóa object khi rollout.
4. Kiểm tra restore trên local disposable tương thích PG17/vector0.8.2, không bật
   worker/provider/email/webhook. Đối chiếu history, aggregate counts, FK/invariants,
   schema/security. Không restore thử đè project hiện tại. Không yêu cầu dựng staging.
5. Giữ 18 migration đã apply nguyên trạng. Sáu pending theo thứ tự:
   `20261211142752` → `20261215021153` → `20261215041037` →
   `20261215053458` → `20261215101000` → `20261216040000`.
6. C-R đã chứng minh CLI 2.109.1 với outer COMMIT trong file có thể commit DDL trước
   history INSERT. Candidate bỏ outer markers cho transaction batch của CLI và cấp/
   thu CREATE khi transfer owner đã PASS local. Đây là sửa tính toàn vẹn thực tế,
   chưa phải source được áp dụng. Chỉ sửa đúng đường rollout này và kiểm thử phạm vi
   thay đổi; không đổi function body/guards hoặc hồi tố history. Cloud actor phải đủ
   quyền owner/grant thực; URI-only TLS của CLI không đủ, dùng cấu hình TLS đã kiểm chứng.
7. Migrate từng file, đối chiếu committed prefix và history sau mỗi kết quả không rõ.
   Mất ACK không đồng nghĩa rollback. Không tự rerun hoặc repair history khi schema lệch.
8. Postflight dùng [SQL sẵn có](operations/cloud-rollout-postflight.sql): 24 version,
   RLS/owners/functions/search_path/grants/constraints và readiness. Phân loại ngoại lệ
   CRLF/search_path đã duyệt bằng bằng chứng gốc, không bỏ qua mismatch mới.

Rollback API/container bằng script digest hiện có. Database không có down migration
an toàn được chứng nhận: lỗi trước COMMIT rollback file; prefix đã commit phải đối
soát rồi sửa tiến hoặc phục hồi backup theo quyết định rõ ràng. Không tự xóa bảng,
đổi history hoặc restore Cloud chỉ vì API health lỗi.

## Runtime và client

| Process | Cấu hình cần thiết, chỉ cấp phần thực sự dùng |
| --- | --- |
| API | SUPABASE_URL, DATABASE_URL, LEARNING_DATABASE_URL; CONTENT/ASSESSMENT/AGENTS/RAG/OPERATIONS_DATABASE_URL khi dùng module; CORS_ORIGINS đúng Admin origin; môi trường/keyring/trust đã chọn cho managed AI |
| AI worker | AGENTS_DATABASE_URL, MAINTENANCE_DATABASE_URL cho scheduler, RAG/config/keyring/trust và storage theo nghiệp vụ; explicit authorization chi phí; không cần legacy OPENAI_API_KEY cho managed-only |
| Provider test/reindex worker | PROVIDER_WORKER_DATABASE_URL cùng environment/keyring/trust; chỉ chạy job/budget đã cấp quyền |
| Policy operator | AI_POLICY_OPERATOR_DATABASE_URL chỉ ở process operator, không mount vào API hoặc app |
| Storage | R2 private source bucket/endpoint và credentials server-side; không dùng public iterprep-assets cho private knowledge sources |
| Mobile | API_BASE_URL=https://<API-origin>/v1, SUPABASE_URL, publishable key và OAuth client IDs hiện có; native callback click.hwungg.iterprep://login-callback |
| Admin Web | API_BASE_URL HTTPS, SUPABASE_URL và publishable key; /auth/callback của origin Admin được Auth/CORS cho phép |

Không đặt DSN/service-role/provider secret vào dart-define. Không sửa cấu hình
client thành placeholder domain rồi công bố là kết nối được. Provision các role
NOLOGIN đã tồn tại; ba role ABSENT được tạo bởi migration, không tạo trùng thủ công.
Giữ mật khẩu riêng, role SET-only, không superuser/BYPASSRLS/INHERIT, TLS verify-full.

Deploy bằng [script rollback đã nghiệm thu](runtime-deployment.md), pin image digest
và lưu image/config trước đó; không thay VPS runtime bằng source monorepo. Kiểm tra
/health và ba module bằng script, sau đó từng module mới/worker độc lập. HTTP 200
health không chứng minh AI, assessment hoặc RLS readiness. Không bật CD trong đợt này.

## Nội dung thật và nghiệm thu sử dụng

- Import Muse nguyên bản cùng hash/provenance/lineage và idempotency. CLI importer
  hiện chỉ cho local DB: **không bỏ loopback guard** để chạy Cloud. Cần một đường
  import production tối thiểu, target-bound và được kiểm thử trước khi ghi. Không
  tự đổi data_scope/review/parameter để tạo candidate pool.
- Dùng Expert Review hiện có, gắn exact revision/content hash. Review nội dung và
  nguồn là công việc chuyên môn thật; Admin/operator không tự sinh approval thay expert.
  Nếu chuyển RESEARCH sang operational chưa có contract hợp lệ, ghi gap cụ thể;
  không clone/đổi cờ để vượt restriction. Practice-ready không bằng calibrated assessment.
- Corpus sáu nguồn/tám chunk test chỉ là tài liệu ứng viên. Xác minh license/provenance,
  scope và nội dung trước activation/index operational. Kiểm tra citations cả structural
  lẫn chất lượng bằng review thật; không dùng metric lexical offline làm BGE-M3 live metric.
- Generation giữ nguyên gateway/model/pool. IterPrep không tự retry/fallback; nội bộ
  9router có thể retry/failover và không đảm bảo output cap. Owner đã chấp nhận giới hạn
  kỹ thuật này; vẫn phải chốt ngân sách thực thi và quyền upstream, không giả exact call cap.
- BGE-M3 giữ kết quả SINGLE/BATCH cũ. Job index/query có ngân sách riêng; không tự khôi
  phục budget REVOKED hoặc coi provider DRAFT là activated. Dùng các transition đã có,
  không tạo bằng chứng LIVE giả để promote.
- Nghiệm thu thật theo thứ tự: Auth/goal phục hồi sau mở lại → Admin/Expert review →
  assessment/hồ sơ khi đủ điều kiện → PLAN có citations → learner confirm → practice/
  feedback/progress → REASSESS independent families → comparison/ADJUST → confirm.
  Bước thiếu dữ liệu đủ điều kiện trả đúng readiness; ghi rõ bước chưa chạy.
- Ghi lỗi sử dụng và sửa theo mức ảnh hưởng. Giữ evidence cũ; chỉ bổ sung evidence thật
  của đoạn đã chạy, không mở thêm phase/gate hay re-run toàn bộ nghiên cứu.

## Đối chiếu tài liệu nền

[Backup Supabase](https://supabase.com/docs/guides/platform/backups) và
[backup/restore bằng CLI](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore)
được đối chiếu ngày 19/12/2026. Dùng logical backup cho Free plan; không giả định có PITR.
Các runbook rollout trước vẫn là tham chiếu kỹ thuật; chữ NO-GO cũ phản ánh trạng thái
lúc viết. Quyết định Production First hiện tại cho phép tiến hành phần đã đủ quyền và
phụ thuộc, không xóa các lỗi bảo mật/toàn vẹn dữ liệu thực sự.

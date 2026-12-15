# A6 — Chuẩn bị nghiệm thu provider thực tế

Trạng thái: **A6.1 gates implemented for review / operational live NOT_RUN**. A5 được merge tại
`40f56cdc16d2b2561e480da8a373fa83b1804d0f` từ HEAD được duyệt
`b72a7297abeba593073f8f2c1049e661f04a726b`. Không có quyền chi tiêu, đăng ký
policy thực, tạo credential thực, activate production hoặc triển khai trong PR này.
Các tài liệu A0 và code A1–A5 tiếp tục là hợp đồng bảo mật/nghiệp vụ.

## Ba lớp bằng chứng

| Lớp | Ý nghĩa | Không chứng minh |
|---|---|---|
| SYNTHETIC_CONTRACT | Fixture cô lập, socket TLS offline và regression SQL/UI | Backend access, auth hoặc tương thích gateway thật |
| LIVE_COMPATIBILITY | Synthetic INPUT qua đúng backend client đến provider thực, với permit và chi phí được owner duyệt | Semantic correctness, physical model identity, expert approval hoặc calibration |
| Semantic AI quality | Rubric correctness/relevance/clarity/grounding/distractors, reviewer và tập đánh giá có provenance | Không tự suy ra từ JSON hợp lệ hoặc HTTP 200 |

Exporter của PR này tạo **NO_EXECUTION_EVIDENCE**, không tạo bất kỳ lớp evidence
thực thi nào ở trên. Synthetic model/transport không thể promote provider operational.

## Gate đã triển khai trong A6.1

[A6.1 verification/activation](ai-verification-activation.md) thay các refusal vô điều
kiện của preparation bằng guarded commands fail-closed. Positive managed **TEST** đi
qua signed policies, probe jobs/calls thực trong fixture, immutable proofs và activation
transaction; không seed LIVE_COMPATIBILITY thành công hoặc disable trigger.

Positive **OPERATIONAL** acceptance vẫn **NOT_RUN**: chỉ exact persisted LIVE evidence
và owner/operator authorization hợp lệ mới đủ điều kiện. A4 historical fixtures không
phải bằng chứng live. Giữ nguyên ma trận và quyền chi tiêu riêng bên dưới.

## Ma trận live — Generation độc lập

Ứng viên duy nhất: `https://api.xingchiapi.com/v1`, `gpt-6-luna`, Responses,
`OPENAI_RESPONSES_V1` + `XINGCHI_RESPONSES_V1`. Đây không phải default runtime.
Bearer mode, vendor credential và quyền dùng client backend **chưa xác minh**. Không
spoof Codex/User-Agent, replay cookies hoặc dùng client-only entitlement trái phép.

| ID | Thao tác / dữ liệu | Contract cần quan sát | Budget / trạng thái |
|---|---|---|---|
| G0 | Review provider terms/backend access/auth/model route/retention | Owner chấp thuận đúng endpoint/model/auth profile và synthetic-only data use | Không gọi provider; chưa có approval |
| G1 | `probe_kind=PLAN`, suite `iterprep-provider-probe-v1` | POST `/v1/responses`; strict PlanDraft schema hash từ production; store=false, stream=false, no tools; completed/not refused/truncated | Một admitted call, tối đa 512 output tokens và các signed limits chặt hơn; NOT_RUN |
| G2 | `probe_kind=GENERATE` | Exact ProviderQuestion schema, options/correct key/annotations/source contract; strict parser không nới schema | Một admitted call; cùng giới hạn G1; NOT_RUN |
| G3 | ADJUST và schema-enforcement review | Adapter dùng cùng PlanDraft schema nhưng worker hiện không có probe_kind ADJUST. Một output hợp lệ không chứng minh upstream thực thi strict schema | BLOCKED riêng; không đổi PLAN thành bằng chứng ADJUST, không tự gửi prompt mới |
| G4 | Error/refusal/truncation/missing-usage | Safe result codes, usage UNKNOWN khi thiếu, request ID bounded nếu thực sự có | Offline assertions hiện có; deliberate live negative calls cần scope/call budget riêng, NOT_RUN |

Input chỉ là `PROBE_INPUT` trong worker, không learner/JWT/private bank/source thực.
512 tokens có thể không đủ cho một output; truncation là FAIL, không tự tăng limit,
retry hoặc downgrade. `/models` không phải phép thử auth/generation/schema và không
được gọi thêm theo mặc định. Hai positive probes không đại diện mọi capability G0–G4.

## Ma trận live — Embedding độc lập

A6.2 đã chọn self-hosted candidate tại laptop; xem [phát hiện local, private policy
và owner checklist](a62-self-hosted-embedding.md). Model/dimensions/auth vẫn chưa chốt;
live NOT_RUN. Phần dưới ghi baseline yêu cầu, không tự chọn vendor thay cho quyết định này.

Chưa chọn vendor, URL, model, credential, registry/space hay dimensions. Không mặc định
Xingchi cung cấp embeddings hoặc dùng Generation key/header cho Embedding.

| ID | Thao tác | Contract cần quan sát | Trạng thái |
|---|---|---|---|
| E0 | Review backend/data-use, exact immutable registry/space/route/preprocessing/representation | `OPENAI_EMBEDDINGS_V1` + `STANDARD_V1`, explicit/native dimensions mode được chọn tường minh | OWNER DECISION REQUIRED |
| E1 | `EMBEDDING_SINGLE`, một `PROBE_TEXTS` synthetic | Count/index/model/dimensions; finite, nonzero **sau float32**; schema hash gắn text registry ID thực | Một call có permit riêng; NOT_RUN |
| E2 | `EMBEDDING_BATCH`, hai `PROBE_TEXTS` synthetic | Exact indices/count/order/dimensions, không trộn model/space, usage-known distinction | Một call; NOT_RUN |
| E3 | Source-scoped index build và retrieval trên corpus synthetic có quyền sử dụng | Separate INGESTION budget, whole corpus hash/coverage, source ACTIVE, vector lineage, approved space/equivalence; COPY_ONLY zero new provider calls | Không thuộc quyền chi tiêu probe; NOT_RUN |
| E4 | Retrieval relevance + semantic space review | Recall/MRR trên tập có ground truth; relevance policy riêng, không suy equivalence từ model name/dimensions | Chưa có operational threshold/quality evidence |

Probe không lưu vector; không dùng chúng để tự tạo index/equivalence/quality approval.
Reindex, query embedding và generation trong managed integration cần permit/budget
riêng ngoài hai embedding probes. Fake evaluation không phải live retrieval quality.

## Owner approval và operator setup

Trước bất kỳ request có phí nào, approval phải ghi:

- Environment cô lập, actor allowlist và authorization reference ổn định.
- Exact provider ID/version/canonical SHA, credential ID, destination, purpose, model,
  adapter/profile và auth mode; secret được cấp qua kênh riêng, không đưa vào approval/Git.
- Provider xác nhận quyền backend, retention/training/subprocessor/data-use; chỉ fixed
  synthetic input/schema, không gửi hồ sơ/PII/question bank/assessment evidence thật.
- Valid-from/until bao phủ deadline; call count tổng, request/response/token/text limits,
  reservation units, đồng thời, rolling window và toàn bộ các probe được phép.
- Maximum spend theo **currency và minor units** do owner chọn, price/source/version
  được operator xác minh hoặc provider-side hard cap/prepaid credit. Technical units
  không phải tiền; runtime hiện không áp monetary currency cap. Nếu không thể bảo đảm
  ceiling tiền, chặn live; không quy đổi theo giá token chưa xác minh.
- Cách xử lý unknown usage/crash và mọi authorized calls đã tiêu hao; không refund hoặc
  reset permit qua replacement/retry. Không cấp phép live retry ngoài cumulative cap.

Không có con số ngân sách tiền thật mặc định. Owner chưa duyệt các mục trên.

Thứ tự bootstrap, không cần ACTIVE operation config:

1. Operator đặt trust-public Ed25519 registry, separate AES-256-GCM KEK/integrity mounts
   và dedicated verified-TLS database logins trong môi trường cô lập đã được cho phép.
   Không dùng service_role/superuser trong API/worker. Không tạo mount/key thật ở PR này.
2. Đăng ký signed SECURITY document schema_version=1 rồi CAS HEAD_SECURITY. Allowlist
   đúng canonical URL/profile, limits explicit, denied networks và provenance. Widening
   không mở rộng old pins; credentials AAD gắn destination/purpose/environment/version.
3. Admin tạo provider DRAFT qua A5 (write-only secret -> encrypted credential STAGED).
   Rotation tạo revision mới; đọc lại chỉ mask. Backend không đọc key từ frontend config.
4. Operator lấy exact immutable canonical fingerprint vừa tạo để ký BUDGET schema_version=2
   (`budget_class=PROVIDER_TEST`, `unit_definition_id=BOUNDED_PROVIDER_PROBE_V1`). Permit
   gắn exact provider/candidate hash/environment/model/purpose/actor scope,
   LIVE_COMPATIBILITY, authorization_ref, validity và **cumulative** max_calls/max_units.
5. REGISTER_BUDGET rồi CAS HEAD_BUDGET với epoch mới. Pinned, admission-time và current
   security/budget/permit phải hợp lệ tới proposed deadline. Ledger SQL thực thi quota;
   report offline không xác nhận head, revocation, role hoặc số reservation còn lại.
6. Readiness/test admission độc lập Generation/Embedding; mỗi job là một call, không
   tự copy permit giữa purpose. Không cần goal/assessment hoặc config ACTIVE giả.

## Lệnh và API operator cần sau khi được cấp quyền

Các lệnh **chưa chạy** dưới đây có thể mutate local authorized DB hoặc phát sinh chi phí.
Chỉ chạy sau approval chính xác và bootstrap trên DB cô lập; không trỏ Cloud/VPS hiện tại.
Env/mount được operator đặt ngoài history, `.env`, command line và logs. Payload paths
chỉ chứa signed policy/nonsecret IDs; signing private key không vào application.

```sh
# Đã có trong repo: mỗi bước dùng epoch và operation UUID riêng đã được kiểm tra.
python scripts/ai_policy_operator.py REGISTER_SECURITY --payload /secure/security.signed.json --environment <isolated-env> --expected-epoch <epoch> --operation-id <uuid>
python scripts/ai_policy_operator.py HEAD_SECURITY --payload /secure/security-id.json --environment <isolated-env> --expected-epoch <new-epoch> --operation-id <new-uuid>
# Tạo DRAFT/credential bằng Admin HTTPS, rồi ký exact candidate permit.
python scripts/ai_policy_operator.py REGISTER_BUDGET --payload /secure/probe-budget.signed.json --environment <isolated-env> --expected-epoch <epoch> --operation-id <uuid>
python scripts/ai_policy_operator.py HEAD_BUDGET --payload /secure/budget-id.json --environment <isolated-env> --expected-epoch <new-epoch> --operation-id <new-uuid>
```

Các tên `<...>` là giá trị operator phải cung cấp, không phải lệnh copy/paste sẵn chạy.
Operator CLI chỉ import/verify policy đã ký, không tự tạo ký duyệt/data-use/permit.
`AI_POLICY_OPERATOR_DATABASE_URL` phải là `tn_ai_policy_operator_api`, sslmode=verify-full;
API dùng tn_operations, worker dùng `tn_provider_admin_worker_api`, không chia sẻ DSN.
Keyrings yêu cầu private `kek.json`/`integrity.json` (current/key versions); PolicyTrust
đọc `trust.json` chỉ chứa public keys/trust state/environment/kinds. Theo format A2,
backup encrypted DB và key versions riêng; không generate KEK từ provider API key.

Admin HTTPS theo các endpoint hiện có, không gọi trực tiếp provider từ browser:

```text
GET  /v1/admin/ai/policies/current
GET  /v1/admin/ai/provider-versions/{id}/test-readiness
POST /v1/admin/ai/provider-versions/{id}/tests
  Idempotency-Key: <fresh UUID>
  body: {probe_kind, budget_policy_id, permit_id, reservation_units,
         deadline_seconds, reason: "A6_OWNER_AUTHORIZED_PROBE"}
GET  /v1/admin/ai/jobs/{job_id}
POST /v1/admin/ai/jobs/{job_id}/cancel
  Idempotency-Key: <fresh UUID>; body: {reason: "ADMIN_CANCEL_TEST"}
```

Sau kiểm tra **chỉ có đúng job đã duyệt trong environment/owner queue**, worker single
tick (không daemon) với cumulative caps; CLI không có tham số `--job-id`:

```sh
# Có thể gọi external provider, CHƯA ĐƯỢC CẤP QUYỀN trong PR preparation này.
python scripts/provider_worker.py --allow-live-provider-cost --batch-size 1 --concurrency 1
```

Không dùng `--loop`, không queue đồng loạt để rồi vượt owner-approved call budget.
Claim/authorize kiểm tra scope, policy/key trust, ledger, owner và lease; external I/O
ngoài transaction. Deadline hiệu dụng không vượt original deadline, worker lease và
mọi budget guard. Job RUNNING không cho phép INSPECT trước AUTHORIZE matching call.

Sau probe thành công, operator review G0–G4/E0–E4 và ký SECURITY revision có
`provider_acceptances`: exact provider/version/hash/credential/environment/purpose,
Admin actor scope, valid window, hai named check IDs, authorization_ref, backend/data-use
approval, capability_review_ref và strict-schema hoặc embedding-contract approval riêng.
REGISTER_SECURITY + CAS HEAD_SECURITY qua operator CLI như trên; không sửa probe result.

```text
POST /v1/admin/ai/provider-versions/{id}/verify
  Idempotency-Key: <fresh UUID>
  body: {security_policy_ref:{id,version,sha256,environment},acceptance_id,reason}
# Build/review exact index, bind complete DRAFT với hai verification refs.
GET /v1/admin/ai/operation-configs/{id}/impact?action=ACTIVATE
POST /v1/admin/ai/operation-configs/{id}/activate
  Idempotency-Key: <fresh UUID>; If-Match: <impact ETag>
  body: {confirmation_token,acknowledged_maximum,reason}
```

Mọi bước kiểm lại policy/trust/validity/permit/deadline và exact evidence. Token không
phải quyền bỏ qua eligibility. Hiện chưa có quyền chạy các bước operational này.

## Positive integration qua gate hợp lệ

```mermaid
sequenceDiagram
  participant O as Owner/operator
  participant A as Admin
  participant D as Isolated PostgreSQL
  participant W as Bounded worker
  participant P as Authorized real providers
  O->>D: Signed security + budget + exact scoped permits
  A->>D: DRAFT revisions and encrypted credentials
  A->>D: Independently admit exact Generation/Embedding probe jobs
  W->>D: Claim + authorize exact call/lease/pins
  W->>P: Synthetic input outside DB transaction (only after approval)
  W->>D: Guarded terminal safe evidence / usage
  Note over A,D: Operational steps require actual eligible live evidence
  A->>D: Guarded verification from signed grant and exact persisted evidence
  A->>D: Impact/CAS activation with exact AVAILABLE index
  W->>D: Admit PLAN/GENERATE with immutable ai-v2 pins
  W->>P: Exact query embedding + generation, separate budgets
  W->>D: Recheck source/evidence/policy/lease and finalize DRAFT
```

Kiểm tra: real capability evidence và credential/operation/index pins; retrieval exact
chunks/citations; source withdrawal trước/sau finalize; immutable report; no ability
mutation; stale context/policy blocks; unknown usage/replay không gọi lại; generated
question vẫn DRAFT/IRT null, plan chưa ACTIVE. Test fixture không được phát minh live
attestation hoặc bỏ evidence để tới green path. Semantic expert validation là bước riêng.

## Rollback, recovery và report an toàn

- Trước external authorization: cancel exact job bằng API/receipt; khóa mutation thuộc
  đúng phiên Admin. Đổi account, logout hoặc phiên mới cùng account invalidates confirmation.
- Trong request đã gửi: revoke/cancel không thu hồi HTTP; usage có thể UNKNOWN. Finalize
  tái kiểm tra guards; maintenance giải phóng concurrency khi terminal/deadline, không refund
  cumulative authority hoặc retry unknown invocation. Không xóa call/audit/history.
- Sau kết quả thành công: giữ immutable history; current usability khác history. Auth-only
  provider retirement không tự vô hiệu nội dung cũ; integrity/source/evidence withdrawal
  và operation replacement vẫn kích hoạt recovery Phase 9A khi cần.
- Rollback config dùng impact/If-Match/receipt tạo DRAFT mới từ source đủ điều kiện; không
  tái kích hoạt key revoked, sửa historical row hoặc tự confirm learner plan. Activation của
  draft rollback phải qua toàn bộ activation guards như trên. Không tự restore database hoặc bật CD.
- Report allowlist: exact nonsecret refs/hashes/job/call/permit IDs, evidence class,
  fixed result code, bounded usage + usage_known, safe provider request ID riêng internal
  correlation ID, timestamps. Không lưu raw headers/bodies/output/context/DSN/key/exception.
  Usage thiếu không được đổi thành zero hoặc báo giá tiền suy diễn.

## Chuẩn bị offline chạy được ngay

```powershell
backend/.venv/Scripts/python.exe scripts/prepare_provider_acceptance.py --output tmp/a6-prep-unique
# Optional, chỉ khi đã có đề xuất Embedding độc lập, không phải credential file:
backend/.venv/Scripts/python.exe scripts/prepare_provider_acceptance.py --output tmp/a6-embedding-unique --embedding-spec /secure/nonsecret-embedding-spec.json --embedding-registry-id <exact-text-registry-id>
```

Output directory bắt buộc mới; requirements/manifest UTF-8 LF, SHA-256 từ exact bytes đã
ghi, không ghi đè lịch sử. Script không đọc env/key/policy/DB, không network; embedding
spec dùng strict ProviderSpec extra-forbid và explicit registry ID, không infer từ UUID,
model hoặc dimensions. JSON có schema hashes đúng production probes nhưng luôn ghi
NOT_RUN / NOT_DB_VERIFIED / ready_for_activation=false. Không phải signed attestation.

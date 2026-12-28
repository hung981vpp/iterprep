# Assessment Service — Phase 5

Trạng thái: INITIAL Phase 5/6 đã nghiệm thu và merge; Phase 7 adaptive selection review tại PR #5. Không triển khai Cloud/VPS.
Tái sử dụng nguyên engine `assessment/psychometrics.py`, không viết lại Rasch/EAP.

## Tài liệu và quyết định kiến trúc

Đã đối chiếu BA v3.2, SRS v1.0 (FR-06–14), System Design v1.0 (state diagram/T02/A08–15),
[engine](psychometric-engine.md), [boundary policy](posterior-boundary-policy.md),
[database](database.md) và hợp đồng hiện có. Mã nguồn hiện hành là cơ sở thay vì áp
máy móc schema cũ: ví dụ R2 vẫn là storage đã chọn, không quay lại Supabase Storage.

| Module | Trách nhiệm |
| --- | --- |
| configuration.py | Schema policy phía server, kiểm tra grid/prior/engine/scale/stop/boundary |
| selection.py | Hard eligibility và interface Selector; baseline RoundRobinUUID |
| boundary.py | Edge mass, density mode, khoảng cách/credible interval và sticky warning |
| repository.py | SQL, restricted capability, owner locks, receipt/audit và safe DTO projection |
| service.py | Transaction orchestration, readiness/start/restore/answer/stop/transitions |
| schemas.py / router.py | Input whitelist, authenticated learner API, no-store và lỗi an toàn |

`AssessmentService` nhận repository và selector qua constructor; service không chứa SQL,
router không có nghiệp vụ chấm. Server chỉ dựng service khi có ASSESSMENT_DATABASE_URL
cho dedicated login tn_assessment_api và verify-full. Không tự provision credential.
Identity hiện có xác minh bearer; quyền learner/ACTIVE và ownership được kiểm tra lại
trong transaction bằng RLS/helper, không tin metadata role của token.

## Snapshot và cấu hình

Start chỉ nhận goal_id và mode INITIAL. Readiness/start dùng goal thuộc learner hiện
hành, framework PUBLISHED, taxonomy active, cấu hình PUBLISHED version cao nhất.
Không fallback sang config cũ nếu config mới nhất không hợp lệ. Không nhận config,
synthetic flag, số câu hoặc b từ client. REASSESS/baseline bị từ chối trong giai đoạn này.

assessment_configs.settings giữ cấu trúc cũ `method/grid/prior/thresholds/weights/
exclusions/policy_version/min_items/max_items/approved_by`, đồng thời cần object
`assessment_service` version 1. Cấu hình published đã có expert approval guard ở DB.
Object mới phải khai báo tường minh:

- purpose OPERATIONAL hoặc TEST, evidence_ref và engine_version tương thích.
- eap: bắt buộc khai báo đủ grid_min/grid_max/grid_step/prior_mean/prior_sd/quadrature/scale_key;
  extra fields bị từ chối. Không nhận mặc định của EAPConfig khi start hoặc restore.
  Grid/prior cũ phải khớp chính engine; engine Phase 4 giữ nguyên.
- boundary: version/accepted/evidence_ref, edge_band, mass_threshold, distance_threshold,
  credible_level và sticky. Không có threshold production mặc định trong code.
- stop: min_total, max_total, min_per_skill, max_sd; cần đủ coverage cho mọi skill
  của snapshot trong max_total. Chính sách hiện bảo thủ: không bỏ skill optional để công bố.
- selection ROUND_ROBIN_UUID_V1; family_policy UNSEEN_EVER.
- parameter_kind CALIBRATED hoặc PROVISIONAL phù hợp measurement_mode và origin.
- session_seconds/item_seconds (thời hạn tuyệt đối, không kéo dài khi pause).

Cấu hình TEST bị runtime service từ chối. `allow_test_configs=True` chỉ dùng dependency
injection trong test cô lập, không có env/public endpoint để learner bật. Fixture
chứa giả lập tham số/quyền/approval và luôn ghi nhãn SYNTHETIC TEST ONLY; không phải
expert approval hoặc calibration thật. Không thêm SYNTHETIC vào enum production.

assessments.scope_snapshot cố định goal/framework ID+version, config ID+version+settings,
engine_version/config_fingerprint, grid/prior/quadrature/scale/kind, level/technology,
skills/weights/targets đã công bố, selection/stop/boundary và mọi question/parameter
version/b/hash/family được pin. Trigger cũ vẫn ghi scope authoritative. measurement_hash
bao phủ toàn bộ snapshot, chuẩn hóa số JSON tương đương 0.0/0 vì JSONB chuẩn hóa số.
Không bỏ qua kiểm tra engine fingerprint vì khác biểu diễn JSON.

assessment_candidates giữ FK question/parameter và family; question đã duyệt/parameter
đã kích hoạt là immutable, có thể retire nhưng không ghi đè nội dung/b. Restore kiểm tra
measurement_hash, engine/config fingerprint, mọi state serialized, log_weights/count
đồng nhất cột state và diagnostics phù hợp. Không đổi grid/prior/fingerprint giữa phiên.

## Eligibility và selection

Hard filter áp dụng trước candidate pool, kiểm tra lại khi cấp câu/nhận đáp án:
review APPROVED; validation VALID (không PRACTICE_READY); chưa retire; OPERATIONAL;
đúng primary skill/level/technology; parameter đúng version đang active, chưa retire,
activation không ở tương lai; scale/kind đúng; AI chỉ CALIBRATED. Loại mọi family đã
expose cho learner ở bất kỳ ASSESSMENT/PRACTICE/SOLUTION; family đã VOID vẫn đã expose.
Không dùng Muse RESEARCH/UNREVIEWED/IRT null, không tự tạo b hoặc giảm điều kiện.

Pool cần số family distinct >= max_total và mỗi skill đủ min_per_skill; thiếu trả
lỗi rõ. Một family gán nhiều primary skill bị từ chối để không hứa coverage bất khả thi.
Nếu một question có nhiều parameter hợp lệ, chọn version hợp lệ mới nhất, pin ID/version.

Selector nhận pool đã lọc và counts, chọn skill ít answered nhất, tie-break skill UUID
rồi question UUID. Option order giữ thứ tự snapshot nguồn. Đây là baseline tái lập,
không GACAT/CAT hoặc tối ưu Fisher. Interface Selector có thể thay bằng chiến lược đã
chốt trong giai đoạn sau. Trace lý do/strategy/fingerprint/deadline giữ riêng trên DB.

Issuance tạo một ISSUED item; trigger ghi exposure ngay trong cùng transaction. next
lặp trả cùng item, không cấp thêm hoặc ghi exposure lần hai. Câu bị rút khi đang ISSUED
được VOID trước cấp câu tiếp theo; không trả lời được câu đã hết điều kiện.

## Transaction, locks và idempotency

Thứ tự khóa nhất quán: evidence shared advisory (247,5) -> learner goal advisory ->
exposure owner advisory -> receipt
lookup -> session FOR UPDATE -> issued item FOR UPDATE -> posterior state writes.
Khóa goal cùng namespace với Career để không thay goal đồng thời lúc start. Khóa
exposure được trigger dùng chung với Learning issuers; mọi cạnh tranh trên cùng learner
được serialize. Baseline này chủ ý ưu tiên tính đúng, chưa tối ưu throughput mỗi learner.

Mỗi mutation cần Idempotency-Key UUID, operation và SHA-256 canonical body (bao gồm
session/item/option). Cùng key/body trả receipt cũ, không update lại; cùng operation/key
khác body 409. Auth/RLS vẫn kiểm tra trước replay kể cả tài khoản bị khóa sau lần đầu.
Receipt là immutable acknowledgement tại thời điểm request; GET session để đồng bộ
trạng thái mới nhất, không suy từ receipt cũ rằng item vẫn đang ISSUED.

Answer hợp lệ: lock/owner/state/deadline -> exact current item -> live eligibility/pin ->
validate option -> chấm server -> engine update đúng primary skill -> diagnostics ->
ANSWERED/state/count -> stop hoặc cấp tiếp -> receipt/audit -> commit. Lỗi số học,
invalid option, fingerprint, receipt/audit/constraint đều rollback nguyên tử. Engine
update thuần không tự chống trùng; service+DB transaction đảm bảo điều đó.

Deadline dùng DB clock sau khóa. Hết session/item thì cancel+VOID item+receipt/audit
commit một lần, trả 409 assessment_expired/item_expired. Không tăng count, không tạo
result; replay của chính request hết hạn trả lại cùng lỗi. Đây là kết thúc theo policy,
khác với lỗi invalid input/audit phải rollback. GET không làm mutation expiry; mutation
next/answer/resume/pause nhận biết deadline và đóng phiên. Cancel luôn được phép với
phiên đang mở của owner, kể cả hết hạn.

PAUSED cancel cần chuyển ACTIVE nội bộ rồi VOID và CANCELLED trong cùng transaction
vì trigger item hiện yêu cầu ACTIVE. Không trạng thái trung gian nào lộ ra sau commit.
Pause/resume không reset giờ; resume không cấp item mới hoặc đổi snapshot.

```mermaid
stateDiagram-v2
    [*] --> ACTIVE: readiness và snapshot hợp lệ
    ACTIVE --> ACTIVE: answer / next nguyên tử
    ACTIVE --> PAUSED: pause
    PAUSED --> ACTIVE: resume trước deadline
    ACTIVE --> COMPLETED: sufficient / max / cạn pool
    ACTIVE --> CANCELLED: cancel / session hoặc item hết hạn
    PAUSED --> CANCELLED: cancel / deadline
    COMPLETED --> [*]
    CANCELLED --> [*]
```

```mermaid
sequenceDiagram
    participant L as Learner
    participant API as Auth + DTO
    participant S as AssessmentService
    participant DB as PostgreSQL/RLS
    participant E as Rasch/EAP
    L->>API: item_id, option_id, Idempotency-Key
    API->>S: verified user + whitelisted input
    S->>DB: BEGIN, authorize, owner/exposure locks
    S->>DB: receipt hash, session/item locks
    alt receipt exists
        DB-->>S: immutable acknowledgement
    else new answer
        S->>DB: validate owner/status/deadline/pinned item
        S->>E: update primary skill from server b and scoring
        E-->>S: immutable posterior
        S->>S: boundary diagnostics + stop policy
        S->>DB: answer, posterior/count, exposure/next or results
        S->>DB: receipt + audit, COMMIT
    end
    S-->>API: safe DTO, no key/explanation/internal trace
    API-->>L: acknowledgement
```

## Boundary diagnostics và publication

Chẩn đoán trên cùng grid: left/right conditional edge mass, EAP/mode distance hai phía,
mode tại endpoint, equal-tail credible interval theo policy, current warning và sticky
warning/count. Mode tính từ *mật độ* sau bỏ hệ số quadrature (trapezoid endpoint weight
0.5); không nhầm mode của vector khối lượng với mode mật độ. State/diagnostics lưu ở
assessment_skill_states.diagnosis_state, không triển khai Bayesian diagnosis.

Edge mass là xác suất có điều kiện trong miền, không xác suất ngoài miền. Không tự
mở grid hoặc thay prior. Policy thiếu/chưa accepted không mở phiên; diagnostics lỗi
rollback answer. Restore mismatch chặn tiếp tục.

Stop khi đủ min/coverage/SD và không warning, hoặc max_total, hoặc hết pool hợp lệ.
COMPLETED luôn commit đủ skill_results theo deferred constraint hiện có. Chỉ policy
OPERATIONAL + mode CALIBRATED + parameter kind CALIBRATED, target-scale attestation
đúng framework/config version và bằng chứng vẫn hợp lệ,
đủ mọi skill và không boundary warning mới cho MET/BELOW bằng
target snapshot; nếu không, tất cả skill kết quả INSUFFICIENT, theta/SD None và
result_available=false. Không biến prior mean thành năng lực đã đo. TEST hoặc EXPLORATORY/PROVISIONAL không bao giờ
công bố kết luận chính thức, dù đủ count/SD. DTO ghi rõ measurement_mode. Cancel không tạo skill_results.

## Migration tối thiểu và rollback

`20261210064940_assessment_service_access.sql` chỉ local:

1. Tạo tn_assessment_api NOLOGIN/noinherit/nobypassrls với đúng SET tn_assessment;
   ModuleDatabase/Settings chỉ chấp nhận dedicated login và TLS verify-full.
2. Hàm/trigger khóa owner exposure trước INSERT assessment_items/practice_items để
   giảm race giữa modules. Hàm security invoker, revoke public/anon/authenticated/service_role.

Không thêm bảng/cột, không cấp UPDATE result hay client access, không seed config/bank.
Rollback trong một deployment được cho phép riêng: dừng/drain API, gỡ hai trigger và
lock_item_exposure_owner(), revoke membership/connect, gỡ login sau khi kiểm tra không
còn session/dependency. Bỏ lock làm mất bảo vệ cross-module exposure; cần đánh giá trước.
Không rollback các phiên đã ghi bằng cách xóa dữ liệu; không dùng DROP CASCADE.
NOLOGIN cần provision ngoài migration trước khi chạy thật; chưa thực hiện Cloud.

## Kiểm thử và giới hạn

Baseline trước final review: local 312 PASS/4 SKIP native; database 45 PASS;
CI 316 PASS/0 FAIL/0 SKIP, gồm bốn native tests. Kết quả final review mới nằm tại
[phase5-final-review.md](phase5-final-review.md). Test native riêng trong
CI sử dụng PostgreSQL 17 + pgvector disposable, nhiều connection có barrier lúc cùng
đang mở và kiểm tra backend PID khác nhau; không báo PGlite là concurrency test.
Chi tiết run và phạm vi được ghi trong implementation-status và phase5-handoff.

Chưa có published measurement config/boundary policy thẩm định hoặc ngân hàng đủ điều
kiện trên Cloud. Vì vậy code hoàn tất không đồng nghĩa có thể mở phiên chính thức với
72 câu Muse. Chưa native local, chưa profile tải/độ trễ production, chưa deployment
Supabase managed Auth/TLS/pool thực tế hoặc mobile UI. Chưa REASSESS, Bayes/GACAT,
Agent/RAG/Learning/Pilot. Không thêm dependency production mới.


## Final review: liên kết target và scale có phiên bản

Không có cơ sở để hiểu target_theta mặc nhiên nằm trên mọi scale. Tận dụng
assessment_configs.settings (đã immutable sau publication), thêm framework_scale_links
là danh sách attestation do chuyên gia chịu trách nhiệm khi duyệt cấu hình:

| Trường mỗi link | Ý nghĩa |
| --- | --- |
| framework_id / framework_version | Chính xác phiên bản framework có các target đã freeze |
| link_version | Phiên bản hồ sơ attestation, số nguyên dương |
| scale_key | Đúng scale của config, engine và parameters; không chuyển đổi scale |
| evidence_ref | Tham chiếu bằng chứng chuyên gia chấp nhận; không phải suy luận từ JD |

Config ID/version + link_version định danh bất biến của attestation. Framework
publication vẫn chỉ freeze taxonomy/weights/targets và đòi expert approval; nó không
chứng minh measurement readiness. Config publication mới có assessment_service phải
có link tới framework PUBLISHED đúng version và đúng scale, không trùng framework.
Không link framework DRAFT hoặc tự backfill dữ liệu lịch sử. Config legacy không có
assessment_service giữ nguyên, nhưng runtime không coi nó là policy đo hợp lệ.
Một config có thể liên kết nhiều framework, mỗi framework chỉ một scale trong version đó.

Readiness/start từ chối thiếu/sai link. scope_snapshot.target_scale_link giữ nguyên
attestation; measurement_hash bao phủ nó cùng config ID/version/settings và targets.
Restore đối chiếu đúng frozen config row, cả hai bản policy, link và engine fingerprint.
Config version mới chỉ áp dụng cho phiên mới, không thay thế snapshot phiên cũ. Config
đã retire vẫn có thể xác minh phiên cũ qua row immutable; không tự đổi sang version mới.
Snapshot cũ thiếu link/EAP fields bị từ chối restore, không tự vá hoặc suy diễn scale.

DB BEFORE INSERT guard chặn mọi MET/BELOW mới khi link trong snapshot không khớp config,
framework và scale. INSUFFICIENT không tạo claim tương thích. Các result lịch sử không
bị sửa; không tự chuẩn hóa hoặc chuyển đổi theta giữa scale. Attestation là bằng chứng
được phê duyệt ngoài thuật toán, không phải code đã tự xác minh giá trị khoa học của nó.

## Final review: withdrawal và điểm publication

Mọi assessment mutation giữ shared transaction advisory lock (247,5), trước owner/
exposure/session/item locks và trước eligibility/scoring. Statement-level BEFORE
UPDATE/DELETE trigger trên question_versions và question_parameters lấy exclusive
cùng khóa trước khi statement thay hàng. Nó cũng bao phủ review/validation revocation
và parameter activation, không chỉ câu SQL cập nhật retired_at qua API hiện tại.
Không thêm UPDATE privilege hoặc security-definer helper cho tn_assessment.

Đây là fence toàn bank, cố ý bảo thủ: nhiều assessment giữ shared lock đồng thời;
content mutations chờ exclusive. QuestionRepository._command và importer lấy exclusive fence ngay khi vào transaction,
trước receipt/question/family/row locks; không đợi tới trigger sau SELECT FOR UPDATE.
Điều này tránh lock inversion với FK KEY SHARE khi assessment phát hành câu. Các
maintenance writer cũng phải lấy exclusive fence trước mọi pre-lock; trigger bảo vệ
UPDATE/DELETE thông thường nhưng không thay thế quy ước thứ tự khóa cho SQL tùy ý.
Không lấy assessment owner/session locks sau content row locks; không thêm row lock
trên q/parameter cho assessment. Native test đi qua chính QuestionRepository.retire
kiểm tra cả hai thứ tự commit, ngoài các test trigger q/parameter.

**Điểm hiệu lực là commit thành công**, không lúc gửi HTTP, bắt đầu transaction hoặc
giá trị retired_at (có thể dùng transaction timestamp). Withdrawal commit trước fence
assessment: eligibility thấy withdrawal, không chấm current item đã rút và không công
bố từ answered evidence đã rút. Assessment giữ fence trước: withdrawal không commit
được cho tới assessment commit/rollback; publication commit xảy ra trước withdrawal.
Publication là commit atomic của COMPLETED + toàn bộ results + receipt/audit, không
phải status update chưa commit trong _advance(). Statement timeout/deadlock rollback
như các lỗi DB khác; không bypass fence để thử thành công.

Withdrawal sau publication loại evidence khỏi các lần cấp câu/công bố tiếp theo;
không xóa hay sửa kết quả đã công bố hoặc receipt. Kết quả là lịch sử tại publication
point. Xử lý incident, notice/invalidation hoặc reassessment sau publication cần quy
trình/version riêng ở giai đoạn sau, chưa có endpoint hay cơ chế tự sửa lịch sử.
Fence toàn bank chưa phải tối ưu throughput; cần benchmark trước fine-grained locking.

## Final review: GET nhất quán, không mutation

get/current/result dùng REPEATABLE READ, READ ONLY, khai báo trước SELECT set_config
và mọi query identity/session. authorize, current lookup, restore, status/count/item/
results/result_available dùng cùng snapshot. GET có thể trả trạng thái trước một
mutation vừa commit, nhưng không trộn status cũ với count hoặc results mới. Không lấy
fence/owner lock, không cấp câu, đóng expiry, ghi receipt hoặc audit. PostgreSQL tự từ
chối UPDATE trong read-only transaction. Mutations vẫn READ COMMITTED để đọc withdrawal
đã commit sau thời gian chờ fence. Immutable acknowledgement replay giữ semantics cũ.

Native tests dùng đúng ModuleDatabase.transaction, pool restricted và nhiều connection.
Các test giữ transaction tại scoring/publication/read checkpoint, xác nhận exact PID
wait bằng pg_blocking_pids, rồi mới nhả event. GET tests cho answer, completion và
cancellation commit giữa read row và read states/present; response vẫn bằng snapshot
ban đầu. Không gọi PGlite là concurrency verification.

## Final review: migration tối thiểu và rollback

20261210073504_assessment_scale_and_withdrawal_guards.sql thêm ba invoker functions và
bốn triggers: config-link guard, result-link guard, hai withdrawal statement fences.
Không thêm bảng/cột/enum/index hoặc UPDATE grant; không UPDATE/backfill framework,
config hay result có sẵn. Hàm bị revoke EXECUTE khỏi public/anon/authenticated/service_role.
Test synthetic positive path dùng OPERATIONAL discriminator chỉ trong disposable DB
để đi đúng nhánh publication; toàn bộ identity, evidence, bank, target và policy mang
nhãn SYNTHETIC TEST ONLY. Không cài fixture/config này lên Cloud hoặc output production.

Rollback chỉ sau khi stop/drain assessment và content writers: drop bốn trigger rồi
ba function mới, không CASCADE, không xóa field trong frozen config/snapshot hay result.
API cũ không bảo đảm bốn tính chất được sửa; không khôi phục official assessment với
mã cũ và guard đã gỡ mà chưa review lại. Migration trước (exposure lock/entry role)
không bị thay đổi. Chưa apply Cloud hoặc deploy VPS.

Tài liệu PostgreSQL tham chiếu: [advisory locks](https://www.postgresql.org/docs/17/explicit-locking.html#ADVISORY-LOCKS),
[repeatable read](https://www.postgresql.org/docs/17/transaction-iso.html#XACT-REPEATABLE-READ).
Kết quả kiểm thử của lần final review xem [bàn giao final review](phase5-final-review.md).


## Phase 6 — optional Bayesian Knowledge Diagnosis

ModelBundle trong measurement_settings.knowledge_diagnosis tùy chọn, pin bundle và
fingerprints vào session snapshot. Chỉ activated VALIDATED/OPERATIONAL models; SYNTHETIC
qua test injection riêng. Legacy Phase 5 configs/snapshots thiếu key tiếp tục luồng cũ,
không backfill prior. Key có mặt nhưng corrupt/không tương thích không được coi là absent.

Answer gọi runtime adapter với exact qversion/family/selected option ID, cập nhật primary
skill states/scopes, giữ posterior và boundary; answer/Rasch/Bayes/count/next/result/
receipt/audit commit cùng transaction dưới evidence fence hiện có. Missing mapping/likelihood
explicit skip, vẫn cập nhật Rasch hợp lệ; activated state/runtime error rollback toàn bộ.
Restore kiểm model fingerprint/ledger/count tương thích frozen config/session. Version mới
không thay phiên đang diễn ra. GET snapshot và immutable receipts giữ nguyên.

Internal result summary lưu trong skill_results.diagnosis_snapshot, chỉ eligibility theo
policy model và gate measurement/evidence Phase 5, không learner projection. Runtime errors
409 diagnosis_configuration_invalid / diagnosis_state_invalid / diagnosis_update_failed.
Audit ghi outcomes/count, không likelihood/option/key; learner DTO và selector giữ nguyên.
Không Bayes từ nhãn distractor đơn thuần hoặc prior mặc định. Không migration/schema/dependency
mới. [Mô hình, information gain, sequence và research](bayesian-knowledge-diagnosis.md).


## Phase 6 final review — exact content và framework-scoped activation

Model/bundle schema v2 bind VALIDATED likelihood mapping với attested content_hash,
đối chiếu DB ở start/restore. DRAFT/REVISE đổi nội dung giữ IDs không tái dùng likelihood
cũ; không tự gắn hash DB hiện tại vào model cũ. Candidate mapping null hash explicit skip,
không đủ điều kiện diagnosis; eligibility/withdrawal fence không đổi.

applications tham chiếu exact framework/version/scale_link_version và evidence_ref.
Validation toàn bundle (kể cả model không áp dụng phiên), rồi pin active subset và
config ID/version/source fingerprint. Không từ chối chỉ vì model của framework khác có
skill khác; không che cấu hình hỏng bằng filter. Framework không có active model vẫn
Rasch/EAP hợp lệ. Restore kiểm active subset/fingerprint/membership và immutable goal FK.
Config selection vẫn latest PUBLISHED toàn hệ thống; legacy Phase 5 snapshot giữ nguyên.
Không schema migration, grant mới, auto-upgrade model v1 hoặc thay thuật toán.
[Mô hình/binding/versioning](bayesian-knowledge-diagnosis.md), [test/handoff](phase6-final-review.md).


## Phase 7 — frozen adaptive selection

PR #3/#4 đã được nghiệm thu và merge theo quyền người dùng; Phase 7 chỉ mở rộng selector.
MeasurementPolicy hỗ trợ RANDOM_V1/RULE_BASED_V1/IRT_CAT_V1/GACAT_V1 với adaptive_selection
có phiên bản, exact framework coverage scopes và exclusions tường minh. ROUND_ROBIN_UUID_V1
cũ giữ hành vi và raw snapshot tương thích. Constructor selector injection chỉ còn dùng
cho legacy; new strategy dispatch đúng frozen policy, không gắn trace GACAT cho baseline.

Shared live eligibility/exposure/content/parameter pin và withdrawal fence giữ nguyên.
Sau stop check, pure selector kiểm hard family coverage feasibility trong budget còn lại;
COVERAGE_LIMIT hoàn tất nhưng không công bố nếu thiếu evidence. C dùng answered_count,
VOID slot không tăng answered_count; slot vẫn tham gia RNG issuance index và exposure.
New targets không thấp hơn min_per_skill và tổng không vượt max_total.

Context lấy posterior, pinned active models/states, framework weights, server-only answer
history và config/scope fingerprints; scoring không update state. Scoring lỗi rollback
toàn transaction, không fallback; new published config không đổi phiên hiện hành.
GET REPEATABLE READ READ ONLY, receipts, RLS, safe DTO và publication guards không đổi.
Không migration/grant/dependency mới. Chi tiết/công thức/flow/golden/research:
[GACAT](gacat-algorithm.md), [bàn giao](phase7-handoff.md).

## Phase 9A extension

REASSESS uses a pinned compatible published baseline and fresh configured prior, with all
assessment/practice/solution family exclusions. INITIAL/engines/withdrawal/publication/receipts
remain unchanged. [Reassessment](reassessment.md) details provenance, restore and comparison.


## Reviewed research content in exploratory sessions

An explicitly frozen EXPLORATORY session may use APPROVED/VALID RESEARCH content
with active, scale-compatible PROVISIONAL parameters, including AI-origin items.
Research scope, source import identity, family independence, withdrawal fencing and
all other hard eligibility checks remain intact. The default/legacy selector boundary
and CALIBRATED sessions continue to reject research content and provisional AI items.
Exploratory completion still exposes no official theta, MET/BELOW or usable AI gap
assessment. No research weights, difficulty hints or synthetic fixtures become approved
parameters or targets through this change.

Migration `20261219134951_exploratory_reviewed_candidates.sql` replaces only the two
candidate guards with unchanged invoker authority/search_path/grants. It creates no
config, approval, parameter or runtime login and has not been applied to Cloud.
Rollback: stop new exploratory sessions and restore the two previous function bodies
from the committed migrations, then use the previous backend image. Preserve existing
session/evidence history; do not delete answers or edit migration history. Record a
reversal through an additive migration rather than rewriting an applied migration.

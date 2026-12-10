# Assessment Service — Phase 5

Trạng thái: hiện thực INITIAL local, review tại PR #3; không triển khai Cloud/VPS.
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
- eap: mọi giá trị của EAPConfig, gồm scale_key; grid/prior cũ phải khớp chính engine.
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

Thứ tự khóa nhất quán: learner goal advisory -> exposure owner advisory -> receipt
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
OPERATIONAL + mode CALIBRATED + parameter kind CALIBRATED, bằng chứng vẫn hợp lệ,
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

Local full cuối: 312 PASS, 4 SKIP native; database 45 PASS, Ruff sạch.
CI source cuối: 316 PASS, 0 FAIL, 0 SKIP, gồm bốn native tests. Test native riêng trong
CI sử dụng PostgreSQL 17 + pgvector disposable, nhiều connection có barrier lúc cùng
đang mở và kiểm tra backend PID khác nhau; không báo PGlite là concurrency test.
Chi tiết run và phạm vi được ghi trong implementation-status và phase5-handoff.

Chưa có published measurement config/boundary policy thẩm định hoặc ngân hàng đủ điều
kiện trên Cloud. Vì vậy code hoàn tất không đồng nghĩa có thể mở phiên chính thức với
72 câu Muse. Chưa native local, chưa profile tải/độ trễ production, chưa deployment
Supabase managed Auth/TLS/pool thực tế hoặc mobile UI. Chưa REASSESS, Bayes/GACAT,
Agent/RAG/Learning/Pilot. Không thêm dependency production mới.

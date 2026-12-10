# GACAT & Adaptive Assessment — Phase 7

Trạng thái: hiện thực và kiểm thử trên fixture **SYNTHETIC**; chưa có trọng số, policy,
likelihood hoặc ngân hàng production được thẩm định. PR Phase 7 dừng để review.

## Cơ sở và phạm vi

Đã đối chiếu BA v3.2, SRS v1.0 (FR-06–14), System Design v1.0 §10.4–10.5 và §13.1,
[psychometric engine](psychometric-engine.md), [Bayesian diagnosis](bayesian-knowledge-diagnosis.md),
[Assessment Service](assessment-service.md), [boundary policy](posterior-boundary-policy.md)
và schema hiện hành. Tái sử dụng nguyên Rasch/EAP và binary Bayesian engine đã nghiệm thu.
GACAT không thay thế ability estimation hoặc misconception diagnosis: nó chỉ chọn câu.
Không tuyên bố đây là phát minh chưa từng có hoặc tốt hơn mọi baseline.

Các CX còn mở về trọng số, evidence/precision, exposure và likelihood vẫn cần thẩm định.
System Design đã quy định coverage deficit; Phase 7 giữ đúng công thức thay vì tạo ngưỡng
production. Không lấy tần suất JD, mức EASY/HARD hoặc câu Muse làm tham số đo.

## Công thức và normalization SYSTEM_DESIGN_V1

Với posterior rời rạc đã chuẩn hóa của kỹ năng chính:

- `I(q) = 4 × Σ w_j sigmoid(theta_j-b) × (1-sigmoid(theta_j-b))`, thuộc [0,1].
  Đây là expected Fisher information, không phải information tại EAP point estimate.
- `G(q) = max_h [H(p_h) - Σ_o P(o) H(p_h | o)]`, bits, thuộc [0,1].
  Dùng trực tiếp Phase 6 expected_information_gain; maximum giữa mọi hypothesis được
  hỗ trợ trong các activated local models. Không cộng các misconception thành categorical
  distribution. Missing mapping/likelihood, candidate mapping và family đã dùng có reason;
  không có component hợp lệ theo thiết kế thì G=0, không tái phân bổ trọng số.
- `R(q) = published_weight(primary_skill) / max(published_framework_weights)`, [0,1].
  Framework weights phải hữu hạn, dương; không min-max theo candidate pool.
- `C(q) = max(0, target_skill - answered_skill) / max(1, target_skill)`, [0,1].
  Target lấy từ coverage scope của exact framework/version, không đổi giữa phiên.
- `S(q) = alpha I + beta G + gamma R + delta C`. Trọng số hữu hạn, không âm, mỗi số
  không quá 1, tổng bằng 1 với dung sai tuyệt đối `1e-12`. Chỉ rounding vượt 1 trong
  dung sai này được trả 1 ở weighted score; không clipping probability hoặc b của engine.

Không có production defaults. Bộ `.4/.3/.2/.1` chỉ nằm trong research/test factory và
manifest SYNTHETIC. Trọng số zero không bỏ qua kiểm tra tính toàn vẹn model/state/content.
Khi R hằng số trên pool, nó không thay đổi thứ hạng; đây là đặc tính công thức.

## Baselines công bằng và tie-break

| Strategy | Quy tắc |
| --- | --- |
| RANDOM_V1 | Uniform keyed random rank trên cùng hard-feasible pool. SHA-256 của server seed, session ID, issuance index, question version và parameter ID; chọn integer rank cao nhất. Không dùng float rank để phân tie. |
| RULE_BASED_V1 | Chọn kỹ năng ít câu trả lời nhất, sau đó b gần staircase target nhất. Target theo skill = explicit initial_b + explicit step × (correct_count - incorrect_count). Step/initial được đóng băng trước thí nghiệm. |
| IRT_CAT_V1 | Argmax expected Fisher information đã chuẩn hóa I, cùng posterior, filters, coverage và stop. |
| GACAT_V1 | Argmax S với bốn component ở trên. |
| ROUND_ROBIN_UUID_V1 | Phiên Phase 5/6 legacy: giữ nguyên ít câu theo kỹ năng, skill UUID rồi question UUID. |

Sau rank chính, tie theo question-version UUID rồi parameter UUID. Rule-based dùng
skill UUID trước hai ID này khi counts/distance bằng nhau. Không phụ thuộc thứ tự SQL.
Random không có mutable RNG dùng chung; issuance index gồm cả slot VOID, nên restore
không reset chuỗi. Seed/policy nằm trong snapshot server, không nhận từ learner.
Random score là normalized random rank; rule score `1/(1+distance)` chỉ là distance
component của lexicographic rank, không giả mạo chúng thành GACAT weighted sum.

## Hard constraints và coverage feasibility

Mọi chiến lược mới đi qua cùng `selection.eligible`: review APPROVED, validation VALID,
OPERATIONAL, không retired/withdrawn, exact skill/level/technology, parameter activated,
kind/scale đúng; câu AI bắt buộc CALIBRATED. Service kiểm pin question/parameter/content,
exposure UNSEEN_EVER và explicit exclusions trước scoring. Điểm cao không vượt filter.
Không làm thay đổi evidence withdrawal fence đã nghiệm thu.

Mỗi family phải có một primary skill duy nhất. Tính deficit `d_k=max(0,target_k-count_k)`.
Pool/budget chỉ khả thi nếu tổng deficit không quá số lượt còn lại và số family độc lập
còn lại của từng skill ít nhất bằng deficit. Với từng candidate, giả định trả lời nó và
loại toàn family; chỉ giữ nếu các điều kiện vẫn đúng với budget-1. Khi budget bằng tổng
deficit, chỉ kỹ năng còn thiếu có thể được chọn. Coverage bonus vẫn khác hard constraint;
ablating delta không tắt feasibility. Không kéo dài max_items để bù coverage.

Không có eligible item: `NO_ELIGIBLE_ITEMS`. Có item nhưng không thể hoàn thành minimum:
`COVERAGE_LIMIT`. Các kết quả hoàn tất do thiếu coverage không được công bố MET/BELOW.
Coverage target phải khai báo cho mỗi skill trong exact framework/version và không thấp
hơn stop.min_per_skill đã nghiệm thu; tổng không vượt max_total. Điều này giữ semantics
Phase 5 bảo thủ, kể cả skill optional: không âm thầm nới điều kiện publication.

```mermaid
flowchart TD
  A[Owner transaction + shared evidence fence] --> B[Restore frozen config / scope / models / states]
  B --> C{Existing issued item valid?}
  C -->|Yes| D[Return existing safe DTO]
  C -->|No| E[Void withdrawn item if present]
  E --> F{Sufficient or maximum reached?}
  F -->|Yes| K[Complete; evaluate unchanged publication gates]
  F -->|No| G[Live eligibility + pinned candidate integrity + exposure + exclusions]
  G --> H{Hard coverage feasible?}
  H -->|No| K
  H -->|Yes| I[Pure frozen strategy scoring + deterministic tie-break]
  I --> J[Issue item + exposure + internal trace]
  J --> L[Receipt + audit + commit]
  K --> L
```

## Pseudocode

```text
advance(session):
    hold shared withdrawal fence + owner/session/item locks
    restore and verify immutable measurement/model/state snapshots
    if a live issued item exists: return its safe DTO
    void withdrawn item if necessary
    if sufficient evidence or max_items reached: complete through publication gates
    Q = shared live hard eligibility + snapshot integrity + exposures/exclusions
    if Q is empty: complete(NO_ELIGIBLE_ITEMS), retaining publication guards
    if legacy strategy: choose original RoundRobin UUID order
    else:
        validate frozen policy, per-skill posterior and activated diagnosis states
        F = candidates whose issuance leaves all coverage minima feasible
        if F is empty: complete(COVERAGE_LIMIT), retaining publication guards
        for q in F:
            compute normalized I, G, R, C without updating any state
            rank using frozen strategy (keyed random / staircase / IRT / GACAT)
        choose best rank with deterministic UUID tie-break
    issue exact pinned question/parameter + exposure + internal trace
    write receipt and audit, then commit all writes atomically
    on scoring/model error: rollback, never switch strategy
```

## Module và public interface nội bộ

- `assessment/selection.py`: legacy Selector/AdaptiveSelector protocols và shared eligibility.
- `assessment/adaptive.py`: strict policy, Context, feasibility, components, weighted_sum,
  select -> Decision(candidate, trace, stop_reason). Không HTTP/SQL/answer key hoặc update.
- `assessment/configuration.py`: MeasurementPolicy selection và adaptive_selection tường minh.
- `assessment/service.py`: dựng context từ frozen scope, Rasch states, activated Bayes models,
  restored diagnosis states, counts, weights, targets, budget và server answer history.
- `repository.selection_history`: SELECT-only history, phục hồi rule target và next slot.
- `research/simulation/gacat_*`: synthetic factory và chương trình nghiên cứu gọi trực tiếp
  selectors/engines/stop predicate production, không copy một implementation GACAT khác.

Không dependency, migration, bảng hay grant mới: settings, scope_snapshot và selection_trace
JSONB đã có đủ khả năng lưu phiên bản. Rollback triển khai cần giữ code đọc phiên đã pin
strategy mới; không hạ cấp policy hoặc ghi lại snapshot thành legacy. Phiên legacy thiếu
adaptive_selection vẫn restore được, selector injection chỉ áp dụng legacy trong test.

## Policy có phiên bản và snapshot

New selection cần `adaptive_selection` cùng strategy/purpose với MeasurementPolicy:
version `adaptive-selection-1.0.0-dev`, normalization SYSTEM_DESIGN_V1, accepted/evidence_ref,
coverage scopes (framework_id/version/targets), explicit exclusions questions/parameters/
families, weights hoặc null, random_seed hoặc null, rule_initial_b/step hoặc null. Mọi field
đều bắt buộc, ngoại trừ legacy object hoàn toàn vắng. Unknown fields bị từ chối. Scope
coverage khác nhau cho nhiều framework có thể cùng ở một server config; restore phải
chọn exact ID/version, không đoán từ tập skill. Exclusions cũ không rỗng bị từ chối với
new strategy để không âm thầm bỏ qua cấu hình chưa có adapter.

Config PUBLISHED mới nhất toàn hệ thống vẫn là policy lựa chọn đã thống nhất, không
fallback config cũ. Pin toàn settings/policy bằng measurement hash, config ID/version;
Bayes pin source bundle + applications + active models/fingerprints/content identity.
Mỗi scoring validate model/state context/fingerprint và content hash. Không tự thêm
attestation hoặc biến retirement thành đổi likelihood. Không hot-swap config/weights/model.
Model không áp dụng theo thiết kế có G=0; model hỏng phát lỗi `selection_failed` và rollback.

## Transaction và bảo mật

Selection không update EAP hoặc Bayes. Chỉ backend answer hợp lệ mới cập nhật evidence.
Scoring thất bại rollback answer, cả posterior, count, issuance/exposure, receipt/audit.
Không fallback sang RoundRobin. Atomic transaction, owner/session/item lock, shared
withdrawal fence, expiry, read-only REPEATABLE READ GET và immutable replay giữ nguyên.

Trace chỉ lưu nội bộ: strategy/selector/normalization, selected question/parameter IDs,
config/scope/policy/model/state fingerprints, I/G/R/C, weights/contributions/final score,
candidate count/identity hash, feasible count, reason, missing-component reason, tie-break,
issuance index và coverage diagnostics. Không lưu raw posterior/likelihood/b hoặc cả pool
vào trace/public logs. Learner DTO không đổi; không có endpoint chọn strategy/seed/weights
hoặc đọc trace. Selection state không làm thay đổi boundary/publication gate.

## Complexity

Gọi K là số skill, Q là hard-eligible candidates, J là grid points, H là số supported
hypotheses và O là số options. Feasibility O(QK), scoring xấp xỉ O(Q(J+HO)); validation
có thêm chi phí deserialize/fingerprint và kiểm ledger evidence của active models. Memory
O(Q+K+J+model/state size). Đây là implementation rõ ràng để nghiệm thu, chưa tuyên bố
latency production hoặc tối ưu lớn; timing được đo riêng và phụ thuộc môi trường.

## Golden cases

Independent quadrature kiểm I trên Normal prior truncated [-5,5] so với grid step .05,
dung sai 2e-7. Fraction predictive/posterior và Shannon formula độc lập kiểm G, 1e-12.
R/C kiểm từ tỷ lệ framework weight/coverage đếm thực. Không dùng cùng scorer để tạo
expected values.

| Case | I | G | R | C | weights | reference S |
| --- | --- | --- | --- | --- | --- | --- |
| SD qA | .72 | .40 | 1 | .50 | .4/.3/.2/.1 | .658 |
| SD qB | .90 | 0 | .60 | 1 | .4/.3/.2/.1 | .580 |

Test đảo thứ tự dictionary score/candidate pool, zero weights, missing model, stale
content/model/context, forged snapshot, same family, count/history mismatch và rollback.
Native PostgreSQL chạy controlled lock interleavings cho GACAT issuance/withdrawal,
publication/withdrawal, waiting replay rollback và consistent GET. Không suy concurrency
PASS từ PGlite; xem kết quả thực tế trong [handoff](phase7-handoff.md).

## Phương pháp mô phỏng và giới hạn

11 scenarios × ba seeds 247/248/249 × bốn strategies, cùng synthetic learners/bank,
role weights, model, grid/prior, exclusion/coverage/stop trong từng scenario. Trọng số
sensitivity/ablation được khai báo trước, không tuning hoặc chọn seed thuận lợi. Các nhóm:
A fixed budget; B common adaptive stop; C ưu tiên ability/diagnosis; D bỏ G/R/C và I only;
E likelihood đảo, prior sai và ngân hàng thiếu coverage. Hard feasibility vẫn bật ở D.

True theta iid Normal(0,1); latent misconception Bernoulli(.3) độc lập từng skill.
Correctness sinh theo Rasch; nếu sai, chọn B/C theo latent hypothesis và discriminating
strength khai báo của item. Cùng một selected option cập nhật Rasch và Bayes. Potential
outcome hash theo seed/learner/question, không theo strategy: common random numbers.

**Không phải exact matched-model simulation:** Bayes likelihood sử dụng P(A|H)=.5 cố
định, trong khi DGP P(A)=sigmoid(theta-b) thay đổi. Vì vậy evidence rate/số câu/b/ability
có thể ảnh hưởng chẩn đoán. E còn đảo distractor likelihood hoặc dịch prior. Đây là stress
và trade-off tổng hợp, không empirical validation, calibration, nghiên cứu sinh viên hoặc
bằng chứng nhân quả GACAT tốt hơn các baseline. Không dùng kết quả để chọn production weights.
Trong base DGP, correctness factor chung hai hypothesis có thể triệt tiêu khi tính
posterior odds; vì vậy mismatch joint likelihood không đồng nghĩa mọi posterior Bayes
đều lệch. Tuy nhiên predictive option probabilities dùng cho expected gain vẫn giả định
P(correct)=.5, khác xác suất Rasch theo theta/b và có thể làm sai kỳ vọng selection gain.
Các scenario E chủ động thay prior/distractor likelihood để kiểm tra sai đặc tả thêm.

Classification chỉ SYNTHETIC: cần >=2 family, positive p>=.8, negative p<=.2; còn lại abstain.
Precision/recall/F1 chỉ decided cases luôn đi cùng abstention và full-population detection;
Brier trên mọi skill estimate. Không có positive/decision hợp lệ thì metric null, không
ép về 0/1. Không phát hành được câu thì ability/SD là null UNMEASURED, không lấy prior
mean làm năng lực đã đo. Không công bố kết luận misconception hay ability chính thức.

Xuất JSON/CSV bytes UTF-8 + LF và SHA-256 đọc từ chính file thực, timing riêng. Manifest
ghi policies, sizes, seeds, bank/model/source hashes, engine/library versions và commit.
Không ghi đè run cũ; Phase 4/6 artifact giữ nguyên. Kết quả theo seed/skill/scenario và
tất cả phương pháp, timing/trade-off thực tế xem [bàn giao](phase7-handoff.md).

## Hướng tiếp theo sau nghiệm thu

Cần review lựa chọn phương pháp, thẩm định tham số/config/scale và ngân hàng đủ điều kiện
trước khi vận hành. Chưa AI Agent, RAG, Learning Plan, full mobile assessment, reassess,
Pilot API hoặc calibration thực. Không sửa Muse, Cloud/VPS, learner thật; PR mới không
được tự merge. Các vấn đề còn mở được ghi tại bàn giao, không tự chuyển Phase 8.

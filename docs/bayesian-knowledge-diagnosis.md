# Bayesian Knowledge Diagnosis — Phase 6

Lõi nội bộ `binary-bayes-1.0.0-dev`, chưa có model misconception production được thẩm định.
Tách khỏi Rasch/EAP (ability estimation) và lựa chọn câu (RoundRobinUUID hiện có).
Không dùng theta, correct/incorrect probability hoặc distractor tag làm posterior hiểu sai.

## Căn cứ và rà soát nguồn

Đối chiếu BA v3.2 QT-11/12/14, SRS v1.0 FR-11/mục 5.5 và System Design v1.0 mục 10.3,
[engine](psychometric-engine.md), [Assessment](assessment-service.md), [boundary policy](posterior-boundary-policy.md)
và mã nguồn/schema Phase 5. System Design yêu cầu binary marginal Bayes từng giả thuyết,
likelihood mọi phương án, evidence từ họ khác nhau và maximum binary entropy gain.
Các vị trí Rasch/Bayes/module cũ trong tài liệu không thay ownership assessment/diagnosis hiện tại.

Muse v0.3.2 có 72 câu, 216 nhãn option-to-string, 216 chuỗi nhãn khác nhau theo đối chiếu
cục bộ. Không đưa các nhãn/nội dung riêng tư vào docs/Git. Importer giữ misconception_tags
thành question_versions.distractor_tags; đó là annotation ứng viên, không hypothesis ID
chính thức hoặc likelihood đã thẩm định. Không tự nhóm nhãn, đặt prior/likelihood hay dùng
72 câu RESEARCH/UNREVIEWED/IRT null làm evidence assessment. Source SHA-256 giữ nguyên:
`54e9cad586c7851e41856b125cf0760e12288aeac6adaf5d538bffac36226f81`.

## Mô hình và giới hạn diễn giải

Mỗi model thuộc một skill_id + scope_id, có hypothesis_id ổn định và prior p riêng cho
từng giả thuyết H. Mỗi H là biến nhị phân; nhiều H có thể cùng tồn tại. Tổng các posterior
không cần bằng 1: đây không phải các category loại trừ nhau hoặc joint distribution.
Chỉ cặp P(H), P(not H) của từng giả thuyết được chuẩn hóa.

`not H` bao gồm không có H, nguyên nhân khác hoặc hiểu sai ngoài mô hình. Report giữ
`outside_hypotheses=UNQUANTIFIED_NONEXHAUSTIVE`; không lấy 1-sum(P(H)) làm xác suất unknown,
không ép mọi đáp án sai vào nhãn đã biết. Không có categorical catch-all probability
vì chưa có joint model/likelihood cho taxonomy đầy đủ. Model/scope giới hạn ý nghĩa kết quả.

Giả định các quan sát từ những họ độc lập là conditionally independent given H và
not H. Các H không được tuyên bố độc lập thống kê hoặc cộng thành một posterior chung.
Likelihood not H phải được chuyên gia xác định với quần thể/phạm vi phù hợp; co-occurrence,
slip/guessing, phụ thuộc câu và thay đổi quần thể có thể làm giả định sai. Không dùng quan hệ
tiên quyết hay kết quả luyện tập để thêm evidence. Không có thẩm định thực tế trong Phase 6.

Với một question version, option IDs o_i và H_m:

```text
a_i = P(o_i | H_m), c_i = P(o_i | not H_m)
sum_i a_i = sum_i c_i = 1
w_i = a_i p_m + c_i (1-p_m)
p'_m = a_i p_m / w_i
```

Mọi conditional vector gồm tất cả option IDs của exact version, bao gồm đáp án đúng.
Một lựa chọn đúng có thể giảm, tăng hoặc giữ posterior tùy likelihood, không đặt P(H)=0.
Các vector thiếu/sai cấu trúc bị reject; thiếu likelihood được khai báo bằng absence của
component (explicit skip), không tạo vector mặc định hoặc suy từ distractor tags.

## Model, provenance và policy

Model metadata schema v2 gồm schema/engine version, model_id/version, skill_id, scope_id, data_scope,
validation_status, evidence_ref, provenance, hypotheses[], questions[] và policy nullable.

| Thành phần | Trường và ràng buộc |
| --- | --- |
| Hypothesis | hypothesis_id, name, description, prior, evidence_ref; IDs distinct trong model |
| Provenance | author_type EXPERT/RESEARCH/SYNTHETIC, producer, source_version, reference |
| Question mapping | exact question_version_id + attested content_hash, family_id, toàn bộ option_ids, hypothesis_ids, validation_status/evidence_ref |
| Likelihood | hypothesis_id, present[]/absent[] theo option_ids; mỗi vector tổng 1 trong 1e-12, đủ mọi option; validation_status/evidence_ref |
| Evidence policy | version/status/scope/accepted/evidence_ref, min_observations, min_independent_families, min_supporting_families, likely_threshold, qualified_threshold |

Tất cả numeric phải hữu hạn; reject NaN/infinity/bool-as-number/negative/sai tổng, extra
fields, missing required fields, duplicate IDs, unknown hypothesis hoặc option shape sai.
Policy có thể null để tính posterior mà không tự tạo classification thresholds. Không default
prior, likelihood, ngưỡng hay số evidence đủ kết luận. Min count >=2 là guard ngăn một lần
trả lời thành đủ chứng cứ; giá trị vận hành cụ thể vẫn cần policy thẩm định, không lấy fixture.

`CANDIDATE` khác `VALIDATED`. Pure engine hỗ trợ nghiên cứu số học; runtime chỉ kích hoạt
model VALIDATED/OPERATIONAL. SYNTHETIC chỉ qua test dependency injection đã có, không env
hay learner input. Provenance SYNTHETIC cũng bị runtime thông thường từ chối dù đổi scope.
Mapping/likelihood CANDIDATE không cập nhật, lưu skip reason. Trạng thái VALIDATED trong
fixture là nhãn thử nghiệm không phải phê duyệt thật. Chuyên gia duyệt frozen assessment
config hiện có chịu trách nhiệm evidence/provenance; chưa có admin model-authoring workflow.

## Engine nội bộ và state

`backend/app/diagnosis/engine.py` chỉ dùng Python standard library và Pydantic hiện có;
không import FastAPI, PostgreSQL, Supabase, OpenAI hoặc Rasch. Không dependency mới.
Frozen Pydantic models + nested tuples tránh shared mutable state.

| Interface | Kết quả |
| --- | --- |
| DiagnosisModel.from_dict / to_dict / fingerprint | Strict schema, canonical SHA-256 của model đầy đủ, gồm prior/likelihood/policy/provenance |
| initialize(model, context_id) | Prior binary log weights, zero observation/evidence |
| update(model, state, Evidence) | Immutable UpdateResult/state/reason/updated_hypotheses |
| restore(raw, model, context_id=...) | Strict version/fingerprint/scope/context/count validation và replay ledger để kiểm chứng posterior |
| binary_entropy(p) | Shannon binary entropy, bits, h(0)=h(1)=0 |
| information_gains(model,state,qversion) | Gain riêng mỗi H được hỗ trợ, không mutation |
| expected_information_gain(...) | Maximum gain, 0 nếu không component hợp lệ |
| summarize(model,state) | Internal posterior/count/status; không learner response model |

Ví dụ nội bộ với fixture tổng hợp, không cấu hình production:

```python
from app.diagnosis.engine import Evidence, initialize, update
from research.simulation.diagnosis_synthetic import synthetic_model
model = synthetic_model()  # SYNTHETIC TEST/SIMULATION ONLY
state = initialize(model, "synthetic-learner:session")
q = model.questions[0]
result = update(model, state, Evidence(item_id="synthetic-issued-item",
    question_version_id=q.question_version_id, family_id=q.family_id, option_id="B"))
```

Tính cặp log P(H), log P(not H), cập nhật log likelihood và logsumexp hai phần tử bằng
max/log1p. Không nhân liên tiếp xác suất thô; prior 0/1 là zero support thực, không clipping.
`null` trong log_probabilities là encoding tường minh log(0)=-infinity, không JSON NaN/Infinity.
Hai support cùng zero bị từ chối. Observation có predictive mass 0 làm update undefined:
raise ImpossibleObservation, không thay state. IG bỏ outcome đó vì trọng số kỳ vọng đúng 0.

State pin model ID/version/fingerprint, engine/schema version, skill/scope, context session,
observation ledger và hypothesis states. Mỗi observation giữ item/qversion/family/option ID,
updated/skipped outcomes. `observation_count` đếm accepted item observations kể cả skipped;
`evidence_count` từng H chỉ tăng cho component likelihood hợp lệ từ family chưa dùng.
Cùng item/identical evidence trả REPLAY; cùng item khác evidence conflict. Cùng family qua
variant/ID khác lưu observation SAME_FAMILY, không đổi posterior/evidence count H đó.
Family dedup riêng từng H: câu có thể cung cấp evidence H mới mà không đếm lại H đã dùng.

Restore đối chiếu ledger counts, unique item/family IDs, outcome reasons, model compatibility,
recompute posterior và từ chối sửa posterior/log weights hoặc giả skip. State log cho phép
xác suất hiển thị underflow 0 nhưng vẫn giữ log finite để chuỗi evidence ngược phục hồi được.
Resource guard 10.000 observations/256 hypotheses là giới hạn kỹ thuật, không ngưỡng tâm lý học.
Chi phí update/restore ledger và payload tăng theo observations, chưa throughput benchmark.

## Evidence status và publication

| Status nội bộ | Ý nghĩa |
| --- | --- |
| NO_EVIDENCE | Zero valid independent evidence, prior không phải kết luận đã đo |
| INSUFFICIENT | Có quan sát/evidence nhưng thiếu policy/count/family/support hoặc posterior chưa đạt |
| LIKELY | Đạt explicit exploratory policy/count/threshold; vẫn chỉ giả thuyết theo model |
| QUALIFIED | Chỉ khi policy accepted + VALIDATED/OPERATIONAL, model cùng status/scope và đủ evidence/threshold |

Policy phải đòi ít nhất hai observations/họ độc lập và supporting evidence được định nghĩa
bằng likelihood selected option dưới H lớn hơn not H. Prior cao với likelihood không thông
tin không tự thành misconception có chứng cứ. Một đáp án sai đơn lẻ kể cả posterior=1 vẫn
INSUFFICIENT. QUALIFIED có nghĩa đủ điều kiện theo policy/model, không chân lý chắc chắn.

Integration lưu internal result summary nhưng không có learner projection. Diagnostic
publication_eligible còn bị chặn bảo thủ bởi Phase 5 measurement/evidence publication gate
(scale, boundary, count, kind, active evidence). Nếu pure summary QUALIFIED mà gate không đủ,
internal result hạ INSUFFICIENT/false; không thay posterior đã tích lũy hoặc sửa lịch sử.
Điều này không đồng nhất p_m với theta; chưa cho phép công bố diagnosis riêng qua learner API.
Withdrawal sau publication giữ kết quả/receipt immutable theo policy Phase 5.

## Tích hợp Assessment Service và tương thích

`runtime.py` là adapter thuần cho server-owned `assessment_configs.settings.knowledge_diagnosis`
ModelBundle. Không bảng/enum/migration mới; config đã immutable/expert-gated theo schema cũ.
Khi start, kiểm tra toàn bộ bundle với DB: exact framework/version/scale-link provenance,
skill membership và question/family/option/content identity. Sau đó pin CHỈ tập model áp
dụng cho framework/version của phiên, cùng config ID/version và source-bundle fingerprint. Hash measurement bao phủ pin/config như Phase 5.
Mỗi `assessment_skill_states.diagnosis_state` giữ `posterior` + `boundary` cũ và thêm
`knowledge_diagnosis` envelope, gồm states theo scope, context và last outcomes.

Không key knowledge_diagnosis nghĩa Phase 5 semantics; không backfill prior/ledger cho phiên cũ.
Key có mặt nhưng null/sai schema hoặc activated state thiếu/hỏng là lỗi, không fallback missing.
Config model version mới áp dụng phiên mới; snapshot cũ không thay kể cả giữa phiên publish
config mới. Restore kiểm tra exact frozen config và pinned bundle/state fingerprints, model
context và observation_count khớp Rasch answered_count cho kỹ năng chính.

```mermaid
sequenceDiagram
    participant L as Learner
    participant A as AssessmentService
    participant D as PostgreSQL/RLS
    participant R as Rasch/EAP
    participant B as Binary Bayes
    L->>A: item_id + option_id + Idempotency-Key
    A->>D: BEGIN, auth, evidence shared fence, owner/session/item locks
    A->>D: receipt/body hash + exact pinned evidence/eligibility
    alt existing receipt
        D-->>A: immutable acknowledgement
    else new valid answer
        A->>R: primary-skill update + boundary
        A->>B: exact qversion/family/selected option ID
        alt model absent by design
            B-->>A: NOT_CONFIGURED / missing-component skip
        else pinned validated model
            B-->>A: immutable posterior + evidence ledger/outcome
        end
        A->>D: answer + Rasch/boundary/Bayes state + next/result
        A->>D: receipt + audit outcomes + COMMIT
    end
    A-->>L: existing safe learner DTO only
```

Nhận stable backend option ID, không vị trí hiển thị A/B/C/D hoặc index của model/display.
Giữ original shuffled order, dùng mapping option_ids.index(selected ID). Chỉ primary skill
được cập nhật, các scope ở skill đó độc lập. Missing mapping/likelihood không phát minh số:
lưu reason MISSING_MAPPING/MISSING_LIKELIHOOD/UNVALIDATED_*/SAME_FAMILY/NO_MODEL_FOR_SKILL.
Model absent hoàn toàn ghi NOT_CONFIGURED ở audit answer. Audit chỉ scope/skill/reason/count,
không key, option, likelihood hoặc posterior. Receipt không thêm internal diagnosis.

Config invalid trả diagnosis_configuration_invalid; activated state hỏng trả
diagnosis_state_invalid; update error/zero predictive observation trả diagnosis_update_failed
(409). Domain errors không lộ SQL/payload. Error runtime bất ngờ vẫn rollback transaction;
không commit Rasch riêng nếu Bayes đang activated lỗi. Audit/receipt/constraint failure rollback
answer, state/count, issuance/exposure tiếp theo và cả hai posterior. DB fence/RLS/scale guards
và GET REPEATABLE READ READ ONLY giữ nguyên. Chưa endpoint diagnosis mới hoặc Learning Plan.

## Entropy và expected information gain

```text
h(p) = -p log2(p) - (1-p) log2(1-p), 0 log2(0)=0
G_m(q) = h(p_m) - sum_i w_mi h(p'_mi)
G(q) = max_{m in supported(q)} G_m(q), empty maximum = 0
```

Mỗi H có predictive vector riêng đúng binary conditional likelihood; không giả vờ có một
predictive joint option distribution chung giữa nhiều H. Supported chỉ gồm mapped hypothesis,
validated mapping + đủ validated likelihood và family chưa dùng cho H đó. Outcome zero
predictive probability có contribution 0; likelihood không thông tin cho gain gần 0.
Định nghĩa bits [0,1]; chỉ cắt sai số roundoff trong tolerance 1e-10, ngoài tolerance raise
ArithmeticError, không clipping model probabilities. Unsupported gain 0 không nghĩa learner
không có misconception. Không mutation posterior khi tính gain. Chưa đưa gain vào scoring,
normalize weights hoặc thay RoundRobinUUID; GACAT ở Phase 7 cần review riêng.

## Golden và numerical evidence

Independent reference dùng fractions.Fraction + công thức Shannon riêng trong test,
không dùng engine để tự sinh toàn bộ expected values. SYNTHETIC prior=1/5;
P(A|H)=2/5, P(B|H)=3/5; P(A|not H)=9/10, P(B|not H)=1/10.

| Lượt | Option | Posterior Fraction | Actual | Absolute error |
| --- | --- | --- | --- | --- |
| 1 | B | 3/5 | 0.6 | 0 |
| 2 | B | 9/10 | 0.9 | 0 |
| 3 | A | 4/5 | 0.7999999999999998 | 2.220446049250313e-16 |

Prior predictive (A,B)=(4/5,1/5), hypothetical posteriors=(1/10,3/5).
Independent expected gain 0.1525415011250036 bits, actual 0.15254150112500364,
error 5.551115123125783e-17; tolerance abs 1e-12. Chuỗi 1.000 independent families:
500 observations làm displayed p underflow, 500 likelihood ngược phục hồi p=0.5 trong
1e-9 nhờ log state; không mất bằng chứng bằng probability clipping.

## Simulation tái lập và sensitivity

`research/simulation/diagnosis_simulation.py` gọi backend engine trực tiếp, không công
thức inference thứ hai. Ground truth binary, prior/likelihood generating và inferred
đều khai báo trong config/manifest. Option outcomes sinh bằng generating likelihood,
không dùng current posterior để tự tạo ground truth. Có seed/learners/items/prevalence,
prior/likelihood pairs, minimum families, positive/negative thresholds và family-group size.
Repeated-family variants dùng chung generating outcome và bị engine dedup.

Hai run final-a/final-b: seed 247, 300 learner giả lập, 8 items/họ mỗi learner; ba scenarios
cùng truth/responses để so sensitivity. Original population có 61 H-positive giả lập.
Các threshold ở đây chỉ SYNTHETIC research policy (positive .8, negative .2, min families 2),
không production policy. ABSTAIN khi insufficient families hoặc posterior chưa vào decision region.
`insufficient_evidence_rate` gồm toàn bộ abstention do count hoặc posterior uncertainty.

| Scenario | Coverage | Abstain | Precision* | Recall* | F1* | Brier (all) | Mean entropy reduction |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Specified prior/likelihood | 0.946667 | 16/300 | 1.000000 | 0.945455 | 0.971963 | 0.022985 | 0.589343 bits |
| Prior .6 thay .2 | 0.870000 | 39/300 | 0.852941 | 0.983051 | 0.913386 | 0.041868 | 0.753276 bits |
| Likelihood H=(.15,.85), notH=(.75,.25) | 0.913333 | 26/300 | 1.000000 | 0.428571 | 0.600000 | 0.086849 | 0.609286 bits |

*Precision/recall/F1 chỉ trên decided cases; recall này không tính abstained positives
là false negatives. Tỷ lệ phát hiện positive trên toàn bộ 61 truth-positive lần lượt
52/61=0.852459, 58/61=0.950820, 15/61=0.245902. Không đọc conditional metrics mà bỏ coverage.
Brier và entropy tính trên tất cả learner mô phỏng, không chỉ các trường hợp kết luận.
Entropy giảm nhiều với model sai không đồng nghĩa đúng hơn; Brier/case coverage cho thấy giới hạn.

Hai deterministic JSON giống byte, UTF-8/LF, hash tính từ chính readback bytes:
`5be782a929661ba0005dab15b1c6056a7812ec06e9c9edd7f9093d5ba3a71966`.
Thời gian hai run 2.09947s và 2.33121s, phụ thuộc môi trường, không nằm trong deterministic
results. Manifest chứa seed/config/model/fingerprint, engine/library versions, commit SHA,
source hashes và label SYNTHETIC/SIMULATION. Timing/version/commit tách khỏi dữ liệu số tái lập.
Artifact local nằm output/research/phase6-diagnosis/{final-a,final-b}; không ghi DB/hồ sơ learner.
Không ghi đè run-a cũ, không tuyên bố thực nghiệm trên sinh viên, calibration hoặc hiệu quả GACAT.

```powershell
# Từ repository root; output mới chưa tồn tại, không overwrite experiment cũ.
backend/.venv/Scripts/python.exe research/simulation/diagnosis_simulation.py --seed 247 --learners 300 --items 8 --sensitivity --output output/research/phase6-diagnosis/new-run
```

## Giới hạn và hướng tiếp theo

Chưa có official hypothesis taxonomy, validated real prior/likelihood/evidence policy,
empirical calibration, model-authoring UI, learner diagnosis projection, post-publication
incident workflow hoặc Learning Plan. Version/evidence_ref/provenance là attestation phải
được thẩm định bên ngoài code, không tự tạo bằng chứng khoa học. Không migrate Cloud/VPS,
không sửa bank Muse hoặc hồ sơ thật. Không thêm production dependency/schema/migration.

Phase 7 có thể dùng readonly information_gains/expected_information_gain với exact pinned
model/state và hard-eligible question version, rồi đánh giá normalize/weights/selection trace
riêng. Phase này không thay selector, stop policy, theta hoặc dùng diagnosis để suy target.
Local full cuối: 417 PASS/0 FAIL/29 native SKIP; CI source 65c48b8: 446 PASS/0 FAIL/0 SKIP,
gồm 29 native PostgreSQL PASS. Database 47 PASS, Ruff sạch. Một warning Starlette/httpx cũ.
53 numerical/golden/simulation tests, 20 diagnosis integration cases và 11 native cases mới;
assertions Phase 4/5 giữ nguyên. [CI source](https://github.com/hung981vpp/iterprep/actions/runs/48510008160).
Xem [bàn giao Phase 6](phase6-handoff.md) cho Git, manifests, full/native tests và giới hạn môi trường.


## Phase 6 final review — content identity và framework applications

Thuật toán binary Bayes/log-space/entropy/expected gain đã được nghiệm thu giữ nguyên
(AST mọi hàm module-level so với 64c2e2e bằng nhau). Chỉ model/bundle metadata schema lên
**v2**; numerical engine version và posterior state schema không đổi.

### Attested content identity

Mapping v2 bắt buộc field content_hash (64 lowercase hex hoặc null). VALIDATED mapping
không chấp nhận null; CANDIDATE có thể null để biểu diễn chưa xác nhận nội dung, luôn
UNVALIDATED_MAPPING và không update posterior/IG từ component đó. Hash được khai báo
trong model đã thẩm định, không lấy hash DB hiện tại để tự điền model cũ.

Runtime SELECT thêm question_versions.content_hash và đối chiếu cho từng VALIDATED
mapping ở start và restore. QuestionRepository.update tính content_hash mới từ body khi
sửa DRAFT/REVISE dù ID/family/option IDs giữ nguyên. Hash khác bị reject; không tự đổi
likelihood, không đánh dấu mapping cũ đã thẩm định lại. Content hash thuộc fingerprint
model và activation snapshot. Question version ID, family, skill và option IDs vẫn phải khớp.

Hard eligibility/review/calibration/data-scope và shared/exclusive evidence fence giữ
nguyên. Diagnosis mapping không cấp eligibility cho draft, retired hoặc Muse research.
Retirement không đổi content hash hay likelihood; snapshot/fingerprint giữ nguyên, live
withdrawal policy tiếp tục chặn scoring/publication. Hash attestation bảo vệ nội dung;
không phải bằng chứng chương trình tự xác nhận chất lượng khoa học của likelihood.

Không sửa schema DB, không backfill hash/model/config/snapshot lịch sử. Model/bundle v1
thiếu identity/applicability bị từ chối rõ ở validation; không tự nâng version hoặc gắn hash
hiện tại. Nếu sau này vận hành cần dùng lại, phải có attestation thật và new config/model
version qua quy trình được phép riêng. Snapshot Phase 5 thiếu diagnosis key vẫn hoạt động.

### Explicit framework applicability

ModelBundle v2 thêm applications[] với mỗi entry:

| Field | Binding |
| --- | --- |
| model_id | Một model trong bundle; không unknown/orphan model |
| framework_id / framework_version | Exact published framework version đã có trong framework_scale_links của config |
| scale_link_version | Đúng link_version của framework-scale attestation trong config |
| evidence_ref | Bằng chứng model phù hợp phạm vi framework này, không suy từ việc trùng skill |

Mọi model phải có application tường minh; một model có thể chia sẻ giữa nhiều framework
khi khai báo bằng chứng cho từng application. Model ID unique; mỗi framework/version/
skill/scope chỉ một model. Hai framework có thể có model riêng khác nhau cho cùng skill/
scope; không có mặc định global. Các application phải đúng skill membership của framework
trong DB và đúng link_version của config immutable. Không chỉ kiểm skill set của phiên
để rồi vô tình từ chối model thuộc framework khác.

Validation thực hiện **trước projection trên TOÀN BỘ cấu hình**: schema, numeric/model
status/provenance, mọi application/link/membership và mapping/content bindings. Model ngoài
phiên bị hỏng vẫn khiến config invalid; không âm thầm filter nó hoặc fallback config cũ.
Candidate mapping được biểu diễn hợp lệ là explicit unvalidated component, khác corrupt model.

Sau validation, pin có config ID/version, framework ID/version, source_bundle_fingerprint,
active_model_ids, active fingerprints và projected bundle/applications thực sự áp dụng.
Full source bundle vẫn nằm trong measurement_settings immutable. Start/restore chỉ initialize/
update states của active models. Restore tính lại expected activation từ config, đối chiếu
fingerprint/pin và immutable learner-goal framework identity; không nhận rehashed pin từ
framework khác. Chính sách chọn config PUBLISHED version cao nhất toàn hệ thống giữ nguyên.

Framework không có applications là trường hợp không áp dụng theo khai báo: active_model_ids=[],
states rỗng, Rasch/EAP tiếp tục theo policy/eligibility Phase 5. Audit hiện dùng reason
NO_MODEL_FOR_SKILL trong envelope rỗng; đây là không áp dụng theo thiết kế, không phải cấu
hình hỏng. Khác với NOT_CONFIGURED của legacy config hoàn toàn không có diagnosis key và
MISSING_MAPPING/MISSING_LIKELIHOOD trong model có áp dụng nhưng thiếu component.

Regression dùng ba framework synthetic trong một latest config: A/private-A + shared,
B/private-B + shared và C/no-model. Kiểm cả cross-framework provenance/link, broken model
ngoài phạm vi không bị filter, activation pin/goal/fingerprint tampering và real DRAFT/REVISE
stem/options edit+review giữ IDs nhưng stale likelihood bị chặn. Native PostgreSQL còn
chạy lại toàn bộ concurrency/withdrawal/RLS đã nghiệm thu, thêm content và scope cases.

### Artifact lineage

Giữ nguyên ZIP đã nghiệm thu SHA-256
58336d152e72b8671bc799964bde8a2ecb786054a21601afa7ffacd602b87cc2 và 34 file bằng chứng cũ.
Hai run mới seed 247/300 learner giả lập/8 items/3 scenarios được ghi sang
output/research/phase6-final-review/run-a và run-b, không overwrite.

Deterministic SHA cũ: 5be782a929661ba0005dab15b1c6056a7812ec06e9c9edd7f9093d5ba3a71966.
Deterministic SHA mới: 1138263ae786ff2e091088a6931eb5f069f0999b92341fafff6967e2bcf32b39.
Hash thay đổi vì model schema=2 và content_hash attestation thêm vào metadata/fingerprint,
không thay prior/likelihood, entropy hoặc classification algorithm. Tất cả 7.200 steps,
truth/options/posteriors/entropy/counts, configs và metrics khớp dữ liệu cũ chính xác;
max observed numerical delta=0. Hai output mới byte-identical, hash file thực khớp manifest.
Mỗi virtual question trong simulation có synthetic content identity khai báo rõ, không hash
suy diễn cho question thật. Fixture DB tạo model mới với hash fixture, không nâng model cũ.
Chi tiết thực nghiệm/test/CI ở [bàn giao final review](phase6-final-review.md).

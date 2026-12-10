# Assessment API — Phase 5

Prefix /v1, Supabase bearer đã verify, learner ACTIVE và RLS ownership trong mọi
operation. Response no-store; không API cho learner cấp quyền hoặc chọn synthetic.
Mọi POST cần Idempotency-Key UUID. Inputs extra=forbid, không nhận is_correct/theta/b/
skill_id/posterior/config/baseline_id. REASSESS chưa được hỗ trợ (422).

| Method/path | Input | Kết quả |
| --- | --- | --- |
| GET /goals/{goal_id}/assessment-readiness | mode=INITIAL | ready/code; thiếu ngân hàng/config không tạo phiên |
| POST /assessments | goal_id, mode INITIAL | 201 snapshot + current_item đầu tiên |
| GET /assessments/current | — | phiên ACTIVE/PAUSED mới nhất hoặc null |
| GET /assessments/{id} | — | khôi phục snapshot/state đã xác nhận |
| POST /assessments/{id}/next | body rỗng | giữ current item hoặc cấp/stop sau hard filters |
| POST /assessments/{id}/answers | item_id, option_id | ack + count/status/current_item an toàn |
| POST /assessments/{id}/pause | body rỗng | PAUSED; không reset deadline |
| POST /assessments/{id}/resume | body rỗng | ACTIVE + cùng item, chỉ trước deadline |
| POST /assessments/{id}/cancel | body rỗng | CANCELLED, VOID pending, không result |
| POST /assessments/{id}/finish | body rỗng | chỉ nếu điều kiện stop thỏa và không pending item; không force finish |
| GET /assessments/{id}/result | — | COMPLETED session/result eligibility; 409 nếu chưa hoàn tất |

GET không phát hành câu hay tự đổi trạng thái; /next là mutation có receipt. Full list
/candidate pool/trace/debug posterior không có learner endpoint. Readiness là read
hint, start kiểm tra lại cùng transaction, không tin kết quả readiness cũ.

Ví dụ request (placeholder, không chứa câu hỏi thực):

```json
{"goal_id":"00000000-0000-4000-8000-000000000001","mode":"INITIAL"}
```

Session DTO: id, goal_id, status, measurement_mode, answered_count, current_item, result_available,
expires_at, stop_reason, accepted_item_id?, results[]. Current item chỉ có item_id,
number, stem, code_snippet, options[{id,text}], skill_id, expires_at. Không correct_option,
is_correct, explanation, distractor tags, b, parameter ID, candidate pool hoặc trace.
Result mỗi skill chỉ có skill_id/evidence_count/status/theta_hat/posterior_sd; số học
chỉ hiện nếu đủ điều kiện publication. INSUFFICIENT trả null, TEST/EXPLORATORY/PROVISIONAL luôn không công bố chính thức.

## Lỗi nghiệp vụ

| Status | Code | Hành vi |
| --- | --- | --- |
| 401 | invalid_access_token | cần bearer hợp lệ |
| 403 | forbidden | learner không có quyền hiện hành hoặc bị khóa |
| 404 | goal_not_found / assessment_not_found | gồm IDOR, không phân biệt tài nguyên người khác |
| 409 | framework_not_published / goal_not_current / framework_skills_unavailable | không mở phiên |
| 409 | measurement_configuration_missing / measurement_configuration_invalid / measurement_coverage_invalid | không fallback config hoặc hạ coverage |
| 409 | measurement_scale_link_missing / measurement_scale_link_invalid | thiếu link cho framework hoặc link thiếu/sai schema, framework-version hay scale |
| 409 | candidate_pool_insufficient / candidate_coverage_insufficient / family_skill_conflict | không tự giảm điều kiện |
| 409 | assessment_already_open | không tạo session trùng |
| 409 | idempotency_conflict | cùng operation/key nhưng body khác |
| 409 | item_not_current / assessment_not_active / assessment_not_paused / assessment_terminal | không update posterior |
| 409 | assessment_expired / item_expired | cancel+VOID+receipt/audit đã commit, không result/count mới |
| 409 | item_withdrawn | void và cấp lại hoặc stop, không chấm câu bị rút |
| 409 | measurement_state_invalid / measurement_update_failed / candidate_snapshot_invalid | rollback, không publish fail-open |
| 409 | stop_condition_not_met / assessment_not_completed | không force stop/result sớm |
| 422 | invalid_option hoặc validation error | không chấp nhận fields/chế độ/option giả |
| 503 | assessment_unavailable / auth_unavailable | không trả SQL/DSN, Retry-After |

ready=false trả 200 kèm business code đối với các thiếu sót cấu hình/pool; ownership và
auth vẫn 403/404. Idempotency receipt lưu ack bất biến; retry đúng key/body trả ack cũ
kể cả phiên đã tiến xa hơn. Client nên GET session để đồng bộ. Error deadline là
closure idempotent đã commit, khác invalid_option/update/audit rollback.

Client nhận 409 sau request mới thì GET lại state trước retry; không tự tạo key mới để
ép item đã terminal cập nhật lần hai. Pause không kéo dài deadline; read-only GET có
thể cho thấy phiên ACTIVE nhưng expires_at đã qua, mutation tiếp theo đóng theo policy.

## Runtime configuration

ASSESSMENT_DATABASE_URL phải dùng tn_assessment_api, sslmode=verify-full. Đây là khóa
backend riêng, không public client. Ví dụ env để trống trong .env.example; không có
credential được provision hoặc dịch vụ Cloud nào thay đổi trong giai đoạn này.
[Kiến trúc/transaction/state/sequence](assessment-service.md) và
[policy biên](posterior-boundary-policy.md).


## Final review: scale, withdrawal và GET

Readiness/start cần framework_scale_links trong published measurement config, đúng
framework ID/version và scale_key; target_theta không tự có scale mặc định. Snapshot
pin attestation và config version; người học không thể cung cấp link, scale hoặc EAP
config. Thiếu bất kỳ field EAP bắt buộc nào bị từ chối, không fallback defaults.
Restore legacy snapshot thiếu link hoặc không tương thích trả measurement_state_invalid;
không tự sửa dữ liệu lịch sử hoặc chuyển scale. Không thêm endpoint trong final review.

GET current/session/result là REPEATABLE READ READ ONLY. Nếu answer/completion/cancel
commit trong khi GET đang đọc, response có thể là trạng thái trước commit nhưng mọi
field thuộc cùng snapshot. GET không đóng phiên hay ghi audit/receipt; replay POST vẫn
là acknowledgement bất biến, không phải live GET.

Withdrawal hiệu lực tại commit. Scoring/issuance/publication và content retirement
được serialize bằng shared/exclusive fence giữ tới commit. Câu current bị rút trước
fence trả item_withdrawn, không tăng count; answered evidence đã rút làm kết quả
INSUFFICIENT, result_available=false, theta/SD null. Withdrawal sau publication không
sửa result/receipt đã commit. Không tự hiển thị thông báo hồi tố hoặc kết luận mới.


## Phase 6 compatibility

Không thêm learner endpoint hoặc field response cho diagnosis. Các mutation vẫn cùng
input/receipt semantics. Optional server-owned diagnosis model invalid/state corrupt/
update failed trả 409 diagnosis_configuration_invalid / diagnosis_state_invalid /
diagnosis_update_failed; không trả model, likelihood, distractor tags hoặc internal
posterior. Missing model/mapping/likelihood có chủ ý giữ scoring Rasch hợp lệ, audit
reason nội bộ, không tự tạo diagnosis claim. Legacy snapshot không model giữ hành vi cũ.
[Chi tiết Bayes](bayesian-knowledge-diagnosis.md).


## Phase 6 final review: operational bindings

Không thêm endpoint/learner payload. Start/readiness kiểm toàn model bundle có explicit
framework applications và attested content identity trước khi activate subset của phiên.
Cấu hình/schema/content/scope binding sai trả diagnosis_configuration_invalid; activated
snapshot/model/goal binding không tương thích khi restore trả diagnosis_state_invalid.
Không tự sửa hash, chọn config cũ hoặc coi model hỏng là không áp dụng. Framework không
có applicable model vẫn dùng Rasch/EAP, không thêm diagnosis claim. Legacy Phase 5 config
không diagnosis key tiếp tục hành vi đã nghiệm thu.


## Phase 7 — adaptive selection compatibility

Không thêm endpoint hoặc input learner. Strategy/seed/weights/exclusions/coverage targets
chỉ từ versioned server measurement config; scope pin policy và model applications.
Session/current_item/result DTO không đổi, không trả trace/components/likelihood/posterior,
parameter b hoặc candidate pool. Cùng key/body replay ack bất biến, không scoring/issue lại.

Lỗi readiness/start bổ sung: measurement_coverage_invalid cho coverage scope/version/targets
không tương thích; measurement_configuration_invalid cho policy thiếu/sai strategy hoặc
unversioned exclusions. Activated scoring lỗi trả selection_failed (409), rollback toàn bộ;
không chuyển baseline. Stop reason COVERAGE_LIMIT khi còn eligible item nhưng không thể
đạt minimum coverage trong budget; COMPLETED vẫn có thể result_available=false và null
theta. NO_ELIGIBLE_ITEMS giữ nguyên nếu pool rỗng. Legacy RoundRobin snapshots tiếp tục
hoạt động. Xem [policy và bảo mật](gacat-algorithm.md), [kiểm thử](phase7-handoff.md).

## Phase 9A additions

POST assessments adds a strict REASSESS input requiring baseline_id; INITIAL is unchanged.
Readiness supports mode/baseline; authenticated comparison and goal-scoped history are added.
See [API contracts](learning-api.md).

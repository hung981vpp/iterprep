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
| 409 | measurement_configuration_missing / invalid / measurement_coverage_invalid | không fallback config hoặc hạ coverage |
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

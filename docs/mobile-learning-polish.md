# Mobile polish — tập trung vào bước học tiếp theo

PR #40 đã merge đúng HEAD được duyệt, merge commit
`11e2eb18d3b5ee266590671a88bf28bc0fea3323`. Main Checks
[50456835640](https://github.com/hung981vpp/iterprep/actions/runs/50456835640)
PASS: 15 SUCCESS, backend-image SKIPPED theo thiết kế main.

## Quyết định thiết kế

| Phạm vi | Cách trình bày |
| --- | --- |
| Header | Các trang nội bộ dùng compact Cupertino navigation bar, kể cả loading/recovery; giữ nguyên theme, palette và Be Vietnam Pro |
| Home | Ưu tiên yêu cầu đang chờ xác minh, rồi bước PENDING/IN_PROGRESS đầu tiên trong ACTIVE plan còn usable; dùng thứ tự và trạng thái từ server |
| Learning | Số bước nối theo thứ tự gốc, đánh dấu hoàn thành theo trạng thái server; giữ criteria, sources, phiên bản và xác nhận tường minh |
| Competency | Điểm ước lượng, vạch mục tiêu và đoạn ±1 SD trên trục có nhãn; không chuyển theta thành phần trăm hoặc tự phân loại MET/BELOW |
| Practice | Thu gọn mục tiêu/criteria khi có item, đưa câu hỏi và feedback lên trước; cuộn tới item vừa được xác minh, không phát hành câu khác |
| AI Agent | Giải thích vai trò đề xuất việc học có nguồn; trạng thái job thật, bản nháp và quyết định xác nhận của learner |
| Reassessment | Một khối trạng thái với các lý do chưa sẵn sàng thay cho nhiều notice; giữ điều kiện bắt đầu, temporal eligibility và comparison nguyên trạng |
| Login/onboarding | Illustration nhỏ hơn, nút đăng nhập gần nội dung hơn, tiêu đề ngắn; header bước chỉ hiển thị khi còn đủ không gian cho lựa chọn |
| Refresh | Kéo để cập nhật ở Learning/Competency/Practice; giữ nút retry khi lỗi và mọi nút xử lý thao tác chưa rõ kết quả |

## Hợp đồng giữ nguyên

Home tái sử dụng `learningControllerProvider` và repository đã có, không thêm API.
Các GET catalog/learning hiện có có thể chạy sớm hơn khi mở Home. Lookup lỗi không
được diễn giải thành “không có lộ trình”. Không có POST, AI generation, completion,
assessment start hay journal mutation do mở Home. Pending checkpoint được ưu tiên;
route sang practice/reassessment giữ exact goal/plan/task và baseline. Màn đích vẫn
kiểm tra readiness/prerequisite/ownership, không suy quyền từ card Home.

Biểu đồ chỉ vẽ lại theta, SD và target đã được phép công bố. Đoạn ngang ±1 SD là
mô tả độ bất định, **không phải khoảng tin cậy**. Trục mỗi kỹ năng có nhãn riêng;
không so chiều dài giữa các trục. Không vẽ chart khi INSUFFICIENT hoặc thiếu SD;
không đổi số, scale hay publication decision. Phép chiếu tọa độ chỉ phục vụ layout.

Practice giữ ValueKey của câu theo scope/item và option ID gốc. Focus được đổi sau
khi nhận item/feedback hợp lệ, tôn trọng reduced motion; không retry, phát hành hoặc
chấm đáp án trên client. Lời giải chỉ xuất hiện từ feedback backend như trước.

Không đổi backend, DTO, repository, controller nghiệp vụ, journal/CAS/single-flight,
engine, schema, dependency, CI, theme tokens hoặc tab bar. `AppPage.onRefresh` chỉ
là affordance native cho các callback refresh có sẵn, không tạo design system mới.
Worktree Gemini và `.vscode/` được giữ nguyên.

## Validation và giới hạn

Kết quả local/CI và ảnh Pixel cuối được ghi trong PR theo exact HEAD. Kiểm thử tập
trung vào next-step identity, pending/stale recovery, nguồn task, one-SD/no-plot khi
thiếu bằng chứng, focus sau issuance/answer và kéo refresh không phát sinh mutation;
giữ các regression auth, replay, quyền sở hữu, publication và confirmation hiện có.

Ảnh từ entrypoint debug M3 với fixture SYNTHETIC và fake provider trong môi trường
cô lập. Không coi ảnh là bằng chứng AI/Auth live hoặc calibration. Không gọi lại
Embedding/Generation, không sửa gateway/Cloud/VPS/R2/CD. Không thay evidence cũ.
iOS native và nghiên cứu usability với người học thật chưa chạy trong lượt này.

Ảnh Pixel chọn lọc tập trung vào các quyết định thiết kế, không chụp lại toàn bộ
ma trận cũ. Onboarding được xem bằng cách đổi tạm initial route của entrypoint
**debug-only** M3 rồi khôi phục nguyên byte; không thêm switch hoặc route production,
không lưu mục tiêu. Login dùng sign-out của FakeAuth, không gọi OAuth. Fixture đã
hoàn thành practice đúng tiêu chí nên Home chỉ tiếp bước REASSESS như server trả về;
không sửa dữ liệu để ép một trạng thái đẹp hơn. Feedback của task đã hoàn thành vẫn
xem được, nhưng không còn hiện các nút generation/issue/complete đã bị vô hiệu hóa.

Local full Mobile: **626 PASS, 0 FAIL, 0 SKIP** (main PR #40: 615; thêm 11 test).
Flutter analyze/format PASS; Android debug build PASS. Coverage mới gồm native pull
refresh không tự chạy, next-step scope/baseline/pending/stale/skipped/signed-out,
plot/no-plot khi thiếu bằng chứng, focus item/feedback và task server-completed.
Test trình bày được cập nhật theo nhãn mới và thao tác kéo refresh; các assertion
payload, no-mutation, exact identity, attempts, confirmation và publication giữ nguyên.

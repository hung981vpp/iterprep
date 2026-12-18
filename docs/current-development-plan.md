# Kế hoạch phát triển hiện hành — IterPrep

Deadline nộp đồ án cá nhân là **22/02/2027**. Bản rà soát ngày 17/12/2026 là
kế hoạch hiện hành. Ưu tiên hoàn thành các đoạn người dùng thao tác được,
thuật toán thích ứng, AI Agent, UI/UX và thực nghiệm.

## Nguyên tắc và ưu tiên

Tận dụng kiến trúc và chức năng đã có. Chỉ bổ sung cơ chế mới khi cần giải quyết
một yêu cầu thực tế. Blocker phải ảnh hưởng trực tiếp tới tính đúng đắn nghiệp vụ,
bảo mật, toàn vẹn dữ liệu hoặc khả năng vận hành của công việc liên quan.

| Mức | Phạm vi |
| --- | --- |
| MUST HAVE | Một môi trường demo ổn định; một track Backend Python/Fresher có nội dung đủ điều kiện; Auth và mục tiêu; Assessment → hồ sơ năng lực → AI plan → xác nhận → practice → reassessment → ADJUST; AI/RAG thật có ngân sách; thực nghiệm, báo cáo và bản demo |
| SHOULD HAVE | Hoàn thiện UX cùng Gemini, thử khả dụng, đo latency/chi phí AI và bổ sung nội dung thiếu |
| DEFERRED | HA/đa vùng/autoscaling, mở rộng ngành/provider, crawler/PDF phức tạp, automatic CD, nền tảng pilot đầy đủ khi đề cương không bắt buộc |

Giữ đầy đủ bảo mật và điều kiện phát hành đã hoàn thành. Dữ liệu DEV ONLY và
synthetic phải được ghi nhãn; phép đo chính thức vẫn cần evidence hợp lệ. Việc
migrate Cloud phụ thuộc backup/recovery và quyền được cấp riêng. Gate của một
công việc chỉ chặn công việc đó. Scope pilot/calibration theo đề cương cần được
đối chiếu với giảng viên trước khi lập thực nghiệm người học thật.

## Lịch làm việc đến ngày nộp

| Thời gian | Kết quả ưu tiên |
| --- | --- |
| 17–27/12 | Backend local, Auth thật, lưu mục tiêu; chốt nội dung/AI và yêu cầu đề cương |
| 28/12–10/01 | AI/RAG thật được cấp quyền, review nội dung và nối các đoạn nghiệp vụ |
| 11–24/01 | Hoàn tất vòng học trên thiết bị và Admin/Expert, sửa lỗi cản trở sử dụng |
| 25/01–07/02 | Thực nghiệm, đánh giá AI/RAG, tổng hợp kết quả và giới hạn |
| 08–14/02 | Hoàn thiện UX, báo cáo, hướng dẫn, bản cài và video; đóng phạm vi |
| 15–21/02 | Dự phòng lỗi nghiêm trọng, kiểm tra bản nộp và tập bảo vệ |
| 22/02 | Nộp đồ án |

Viết báo cáo song song. Những khả năng đã xây dựng tiếp tục được giữ và sử dụng.

## M1 — Auth thật và lưu mục tiêu

**Chức năng PASS trên Pixel API33.** Người dùng đăng nhập Google thật, lưu
Backend Developer / Intern / Python (DEV ONLY), xem hồ sơ, đóng hẳn rồi mở lại
vẫn đúng mục tiêu. Backend xác minh một subject xuyên request và đọc lại đúng
một goal hiện hành qua restricted login/TLS.

Checkout `codex/m1-auth-goal`, API loopback port8017 và PostgreSQL loopback riêng.
Cloud Auth được dùng để xác minh tài khoản thử; hồ sơ mirror và goal chỉ lưu
trong database phát triển. Assessment/AI nằm ngoài M1.

M1 đã được duyệt tại exact HEAD `1fb783e99579bca9a87491a689641ff39f30a006`
và merge PR #35 tại `ad4430ec6ce922ec5cf8970c25899b3b05c17817`.
[Main Checks 50075571963](https://github.com/hung981vpp/iterprep/actions/runs/50075571963)
PASS. Bốn evidence gốc M1 giữ nguyên SHA-256 sau khi chuẩn bị M2.

Cách chạy và bằng chứng ở [Nghiệm thu M1](m1-development-acceptance.md).

## M2 — Assessment và hồ sơ năng lực

**Chức năng PASS trên Pixel API33 bằng dữ liệu SYNTHETIC / DEV ONLY.**
Từ mục tiêu M1 đã lưu, app mở INITIAL GACAT, trả lời sáu câu, khôi phục giữa
phiên sau khi đóng/mở app, hoàn thành và điều hướng tới hồ sơ năng lực.
TEST/EXPLORATORY với tham số PROVISIONAL trả INSUFFICIENT và không công bố
ước lượng năng lực. Tiếp tục giữ publication guards đã nghiệm thu.

Launcher phát triển bổ sung Assessment bằng login riêng, TLS verify-full trên
chính PostgreSQL M1 loopback. Engine/API/UI hiện có được tái sử dụng. PR #36 đã được nghiệm thu tại `fbc2674dbd8d915ae05c3032ba4ab80b47eb8277`,
merge tại `619f1dab2f072fa12e92eac6f424daaebe000d1f`. Main CI
[50303539394](https://github.com/hung981vpp/iterprep/actions/runs/50303539394) PASS.

Cách chạy, kết quả và giới hạn ở [Nghiệm thu M2](m2-development-acceptance.md).

## M3 — AI Agent và RAG

Owner chọn Cloudflare Workers AI BGE-M3 cho Embedding, 9router cho Generation.
Embedding live SINGLE/BATCH PASS đúng 2 call, 3 vector native 1024 chiều;
usage UNKNOWN; ảnh Dashboard: 0,03/10.000 Neurons, billing chưa xác minh.
Budget REVOKED, provider DRAFT.
Generation và retrieval NOT_RUN; không chạy lại Embedding. Generation giữ
ứng viên cx/gpt-6-luna, owner chấp nhận cx/gpt-5.6-luna; cần pin một model/account
và chứng minh không retry/fallback trước probe. Không dùng lại ngân sách Xingchi
hoặc tự chuyển model.
Tái sử dụng provider runtime, LangGraph, RAG và worker hiện có.

Sáu ghi chú Backend Python/Fresher, tám chunk và 12 query đối chứng đã được chuẩn
bị với provenance synthetic/unreviewed. Offline acceptance và AI/RAG integration
76 test PASS; evaluation fake chạy hai lượt khớp bytes. Transport/private runtime
237 test PASS sau khi thêm purpose GENERATION vào exact signed grant hiện có. Phép đo M2 vẫn INSUFFICIENT.

[Phạm vi, bằng chứng và blocker M3](m3-ai-rag-acceptance.md).

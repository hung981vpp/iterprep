# Kế hoạch hiện hành — Production First

Cập nhật ngày **19/12/2026** theo quyết định owner. IterPrep là đồ án tốt nghiệp
cá nhân, repository private; deadline **22/02/2027**. Ưu tiên đưa sản phẩm hiện có
vào sử dụng thật sớm, phát hiện lỗi qua trải nghiệm và hoàn thiện vòng học.

## Nguyên tắc

- Dùng Supabase project và VPS hiện có. Không tạo thêm staging, gateway, tầng
  abstraction hoặc cơ chế quản trị. Giữ nguyên kiến trúc và bảo mật đã hoàn thành.
- Chỉ chặn phần triển khai bị ảnh hưởng bởi lỗi nghiệp vụ, bảo mật, toàn vẹn dữ liệu
  hoặc vận hành. AI chưa sẵn sàng không chặn Auth, mục tiêu và Admin nội dung.
- Backup có thể phục hồi trước thay đổi Cloud; deploy bằng digest và script rollback
  đã có. Không reset database hoặc sửa history để che lỗi migration.
- Không giả calibration, expert approval, framework target hay kết quả AI. Dữ liệu
  synthetic chỉ phục vụ regression; không đưa fixture vào database vận hành.
- Không chạy thêm vòng synthetic acceptance toàn hệ thống nếu source/image/migration
  liên quan không đổi. Giữ regression và CI bắt buộc; sửa đúng lỗi tìm được.
- Đánh giá chính thức và practice tách biệt. Khi thiếu evidence/scale/parameter hợp lệ,
  giữ INSUFFICIENT/readiness blocker; không tự công bố MET/BELOW.

## Phân loại công việc

| Mức | Kết quả cần có |
| --- | --- |
| MUST HAVE | Backup/recovery; cập nhật schema và restricted logins; backend mới chạy trên VPS; Mobile/Admin dùng HTTPS production/Auth thật; import Muse có provenance và review thật; nguồn RAG hợp lệ; 9router Generation + BGE-M3 có quyền/ngân sách; vòng học thật trong phần dữ liệu đủ điều kiện; sửa lỗi sử dụng; báo cáo giới hạn trung thực |
| SHOULD HAVE | Cải thiện UX qua người dùng thử, thêm nội dung Python/Fresher đã review, ghi latency/chi phí và đánh giá AI/RAG có rubric, hoàn thiện demo/video/báo cáo song song |
| DEFERRED | Staging mới, gateway/adapter mới khi chưa có nhu cầu, HA/đa vùng/autoscale, tự động CD, thêm provider/ngành học, nghiên cứu synthetic lặp lại không giải quyết lỗi cụ thể |

## Thứ tự triển khai

1. **Chốt source:** PR #41 đã merge tại `7155ae05a81fc5dabd25abbf9f26ff2768d6d4be`.
   Kiểm tra main CI rồi dùng đúng image digest do publish workflow tạo; không bật CD.
2. **Backup và cập nhật Cloud:** kiểm tra lại metadata thay đổi từ preflight được duyệt;
   export nhất quán có Auth/app/history, giữ role/security metadata và credential custody,
   mã hóa ngoài Git, kiểm chứng restore ở target local riêng. Sửa đúng lỗi atomicity/
   authority đã tái hiện trong đường migration rồi áp dụng sáu migration pending theo thứ tự.
   Không lặp Gate I exact-image đã được chấp nhận nếu input không đổi.
3. **Đưa phần lõi dùng thật:** provision đúng login đang thiếu, inject secret qua kênh riêng,
   deploy bằng script hiện có với backup image/config, kiểm tra module; kết nối Mobile và
   Admin với HTTPS/Auth production. Kiểm chứng đăng nhập → /me → danh mục → lưu goal → mở lại.
   Module chưa cấu hình tiếp tục fail closed, không bắt mọi AI credential để API khởi động.
4. **Nội dung thật:** import đúng Muse v0.3.2 dưới RESEARCH/UNREVIEWED/IRT null, không sửa
   72 câu hoặc bỏ guard importer. Expert review nội dung/version/hash và nguồn thật.
   Chỉ phát hành practice/assessment khi đúng workflow và điều kiện tương ứng; import
   thành công không đồng nghĩa có candidate pool đo năng lực chính thức.
5. **AI/RAG và vòng học:** dùng 9router `cx/gpt-5.6-luna`, account pool được phép và
   Cloudflare `@cf/baai/bge-m3` độc lập. Chốt upstream authorization, quota/spending trước
   execution; dùng các policy/credential/worker/index đã có. Không chạy lại Embedding probe.
   Index corpus có quyền sử dụng và review, kiểm tra retrieval/citations, rồi PLAN → xác
   nhận → STUDY/PRACTICE → REASSESS/ADJUST trên evidence đủ điều kiện. Thiếu calibration
   hoặc assessment evidence hợp lệ thì báo rõ, không nối bằng fixture.
6. **Sử dụng và sửa lỗi:** ghi lỗi từ thao tác thật trên Pixel/Admin, ưu tiên lỗi cản luồng;
   cập nhật trải nghiệm và thực nghiệm/báo cáo, không mở rộng feature chỉ để đủ phase.

[Checklist triển khai và blocker đang có](production-first-rollout.md) là danh sách
hành động vận hành, không thêm gate/subsystem. Các biên bản M1/M2/M3 bên dưới là
lịch sử nghiệm thu local, không chứng minh production readiness.

## Lịch ưu tiên đến hạn nộp

| Thời gian | Kết quả ưu tiên |
| --- | --- |
| 19–27/12 | Backup, schema/runtime và Auth/goal/Admin chạy thật; bắt đầu review nội dung |
| 28/12–10/01 | AI/RAG được cấp quyền/ngân sách, nội dung có nguồn, thực hiện vòng học trong phần đủ evidence |
| 11–24/01 | Sử dụng thật, sửa lỗi, bổ sung nội dung và đánh giá chất lượng |
| 25/01–07/02 | Thực nghiệm theo quyền và dữ liệu thực có, tổng hợp kết quả/giới hạn |
| 08–14/02 | Hoàn thiện UX, báo cáo, hướng dẫn, bản cài và video; đóng phạm vi |
| 15–21/02 | Dự phòng lỗi nghiêm trọng, kiểm tra bản nộp và tập bảo vệ |
| 22/02 | Nộp đồ án |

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
Generation và retrieval NOT_RUN; không chạy lại Embedding. Phương án hiện hành
là 9router nguyên bản, `cx/gpt-5.6-luna`, account pool đủ quyền. Owner đã chấp
nhận giới hạn retry/failover nội bộ và output cap; không yêu cầu sửa gateway hoặc
fixed-account routing. Còn cần quyền backend upstream và ngân sách/quota thực thi.
Không dùng lại ngân sách Xingchi hoặc tự chuyển model.
Tái sử dụng provider runtime, LangGraph, RAG và worker hiện có.

Sáu ghi chú Backend Python/Fresher, tám chunk và 12 query đối chứng đã được chuẩn
bị với provenance synthetic/unreviewed. Offline acceptance và AI/RAG integration
76 test PASS; evaluation fake chạy hai lượt khớp bytes. Transport/private runtime
237 test PASS sau khi thêm purpose GENERATION vào exact signed grant hiện có. Phép đo M2 vẫn INSUFFICIENT.

[Phạm vi, bằng chứng và blocker M3](m3-ai-rag-acceptance.md).

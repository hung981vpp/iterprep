# Danh mục onboarding ban đầu

Danh mục ngày 10/12/2026 bao phủ cả năm vị trí đang active trên Supabase Cloud.
Mỗi hướng có hai khung **DRAFT**: INTERN và FRESHER. Đây là đề xuất phạm vi kỹ năng,
chưa phải chuẩn năng lực đã được chuyên gia thẩm định.

| Vị trí | Hướng công nghệ | Khung |
| --- | --- | --- |
| Backend Developer | Python, Node.js | 4 nháp |
| Frontend Developer | React, Vue.js | 4 nháp |
| Fullstack Developer | React + Node.js, React + Python | 4 nháp |
| Mobile Developer | Flutter, React Native | 4 nháp |
| QA / Tester | Manual Testing, Playwright | 4 nháp |

Tổng: 10 công nghệ, 42 kỹ năng và 20 khung nháp. Manual Testing là hướng kiểm thử
trong danh mục lựa chọn, không phải tên thư viện. Không thêm vị trí ngoài năm vị trí hiện có.

## Nội dung cần duyệt

[Manifest](../supabase/catalog/onboarding-v1.json) ghi tên, mô tả kỹ năng và danh sách
đề xuất theo vị trí/công nghệ/cấp độ. Phạm vi Fresher kế thừa Intern rồi bổ sung kỹ năng;
đây là đề xuất biên soạn, không phải kết luận thực nghiệm từ các tài liệu tham khảo.

**Chưa có weight, target_theta hoặc ghi chú duyệt từ chuyên gia.** Vì vậy các khung
chưa có dòng framework_skills; danh sách kỹ năng đề xuất nằm trong manifest và audit
của từng bản nháp, trường proposed_skill_codes. Không chèn số mặc định để vượt điều kiện công bố.

Chuyên gia đối chiếu manifest, chọn kỹ năng và nhập weight/target_theta qua Admin Web
hoặc PUT /v1/admin/content/frameworks/{id}/skills, kiểm tra publication-check, rồi
công bố với approval_note. Xem [quy trình Content API](content-api.md). Việc công bố
khung không tự mở đánh giá: ngân hàng câu hỏi và cấu hình đo vẫn cần hoàn thiện riêng.

Mobile chỉ đọc khung PUBLISHED nên hiện chưa hiển thị các hướng này ở bước công nghệ.
Danh mục kỹ năng và các bản nháp có thể đọc trong Admin Web; form kỹ năng của từng
khung còn trống cho đến khi chuyên gia gán kỹ năng cùng mục tiêu đo.

## Nạp dữ liệu

Script dùng CONTENT_DATABASE_URL trong backend/.env với login tn_content_api.
Mọi ghi chạy qua Content capability, transaction-local actor/role, RLS và audit.
Actor phải là profile ACTIVE đã có grant admin hoặc expert. Không cấp thêm quyền.
Actor là người quản trị ủy quyền chạy import; processor trong audit ghi rõ tên script.

```powershell
backend/.venv/Scripts/python.exe scripts/seed_onboarding_catalog.py --actor <profile-uuid>
backend/.venv/Scripts/python.exe scripts/seed_onboarding_catalog.py --actor <profile-uuid> --apply
```

Lệnh đầu chạy thử rồi rollback cả dữ liệu và audit. --apply lưu toàn bộ trong một
transaction. Chạy lại giữ nguyên các họ khung đã có, không tạo phiên bản mới hoặc
ghi đè sửa đổi của chuyên gia. Danh mục trùng code nhưng khác tên hoặc đã inactive
làm rollback toàn bộ. Danh sách vị trí active thay đổi thì cần cập nhật manifest trước.

Không chứa credential, không thay schema, quyền, Auth hoặc dữ liệu học tập.

## Nguồn tham khảo cho phạm vi kỹ năng

Các nguồn sau hỗ trợ biên soạn chủ đề; không cung cấp ngưỡng theta hoặc trọng số
cho khung IterPrep. Mô tả kỹ năng trong manifest do dự án soạn lại, không chép nội dung nguồn.

- [React Learn](https://react.dev/learn)
- [Vue Introduction](https://vuejs.org/guide/introduction.html)
- [Python Tutorial](https://docs.python.org/3/tutorial/)
- [Node.js Learn](https://nodejs.org/en/learn/getting-started/introduction-to-nodejs)
- [Flutter learning pathway](https://docs.flutter.dev/learn/pathway)
- [React Native Introduction](https://reactnative.dev/docs/getting-started)
- [Playwright documentation](https://playwright.dev/docs/intro)
- [ISTQB Foundation Level](https://istqb.org/certifications/certified-tester-foundation-level-ctfl-v4-0/)

## Kết quả kiểm tra trên Cloud

- Preview rollback: 0 công nghệ, 0 kỹ năng, 0 khung và 0 audit import còn lại.
- Apply: 10 công nghệ, 42 kỹ năng, 20 nháp và 72 audit; mỗi vị trí đúng 4 nháp.
- Apply lần hai: tạo 0 dòng mới, giữ nguyên 20 họ khung.
- Content repository đọc đủ 20 nháp; Learning repository thấy 10 công nghệ nhưng 0 khung công bố.
- Publication-check trả ready=false, issue empty_framework; chưa có mục tiêu người học.

## Tiêu chí dữ liệu thật

Người quản trị xác nhận không sử dụng số giả định. Giữ toàn bộ 20 khung ở DRAFT,
không tự gán trọng số/ngưỡng hoặc ghi nhận phê duyệt thay cho thẩm định thực tế.
Các con số minh họa trong tài liệu không phải đầu vào để công bố. Danh mục 42 kỹ
năng và ánh xạ trong manifest vẫn là đề xuất biên soạn chờ rà soát; việc đã lưu
vào Cloud không chứng minh nội dung đã được chuyên gia duyệt.

Đối chiếu tài liệu gốc: SRS v1.0 phần quản lý khung quy định cấu hình trọng số/ngưỡng
được kiểm tra, không tự gán từ AI; System Design v1.0, bảng framework_skills, quy
định không tự cấp ngưỡng từ AI. CX-01 vẫn cần chốt phạm vi kỹ năng và mục tiêu.
Không có bộ ngưỡng đã thẩm định trong các tài liệu hiện có để nhập thay.

Đã xác minh Cloud sau khi dừng thao tác: 20 DRAFT, 0 PUBLISHED, 0 RETIRED,
0 framework_skills, 0 audit công bố từ script và 0 learner_goals. Các file bộ số
tạm và script công bố vừa soạn đã được gỡ khỏi workspace.

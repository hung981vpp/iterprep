# Mobile UI audit — Pixel, clean Cupertino

## Phạm vi và phối hợp

PR #39 được owner duyệt ở `b3b2bf2` và merge bằng merge commit
`a379d1b850e2244c45b59ee5fa0aff83d6ffff61`. Main Checks
[50450971431](https://github.com/hung981vpp/iterprep/actions/runs/50450971431)
SUCCESS (15 SUCCESS, backend-image SKIPPED theo thiết kế). Local main fast-forward;
CD vẫn tắt (không có `ITERPREP_CD_ENABLED=true`). Evidence M1/M2/M3 được pin hash.

Owner xác nhận Gemini không sửa mobile lúc này. Worktree thiết kế
`tmp/worktree-design-system` sạch ở detached `2c67b71`; chỉ đọc để đối chiếu.
Không sửa worktree đó, theme tokens, tab bar, Admin Web, backend/API/controllers,
provider/gateway/migration hoặc dữ liệu Cloud. Codex sửa presentation mobile và
widget regressions; phần handoff dưới ghi contract để Gemini tích hợp.

## Vấn đề ưu tiên

| Màn hình | Vấn đề trước | Hướng sửa |
| --- | --- | --- |
| Home | Masthead + kicker + slogan hai dòng trước goal; hai lối vào Learning trùng nhau | Header ngắn, goal/CTA lên trên, bỏ marketing card trùng |
| Assessment | Tiêu đề/giải thích chiếm nhiều màn; status nằm trong card riêng | Header gọn, question và tiến độ rõ; giữ warning và controls |
| Competency | Status/skill lặp ở nhiều card; số liệu trong card lồng; nhiều khối giải thích | Một skill/card phẳng; số liệu và evidence rõ, giải thích mở rộng |
| Learning Plan | UUID/nguồn luôn mở, hai panel trong mỗi task, lịch sử dài; CTA xác nhận ở rất xa | Giữ criteria/progress, disclosure cho IDs/provenance; rút ngắn card, gọn lịch sử |
| Practice | Task panel lồng, nhiều notice; nút generation đứng trước câu đang làm | Câu/feedback là trọng tâm, metadata phụ gọn; warning và server criteria giữ nguyên |
| AI Agent | Lặp toàn bộ Learning Plan thay vì tập trung job và bản nháp | Giữ trạng thái AI và explicit actions; active plan dùng summary/link |

Giữ Be Vietnam Pro, palette Warm Editorial/Midnight Navy, Liquid Glass tab bar,
semantic color tokens và touch target. Không biến theta thành phần trăm hoặc thay
ngưỡng/điều kiện publication. Không ẩn error, pending replay hay source-withdrawal warning.

## Kiểm kê routes

Các màn hình chính: `/home`, `/assessment`, `/competency`, `/learning`, `/ai`,
`/practice/:plan/:task`, `/reassessment/:plan/:task`, `/history`, `/profile`,
`/profile/account`, `/goal`, `/goal/history`, `/onboarding`, `/login`.
`/start` là readiness/redirect; `/auth/callback` dùng lại Login. Launch intro là
luồng native/bootstrap riêng, không suy nghiệm thu nó từ entrypoint fixture.

Pixel dùng entrypoint debug synthetic của M3, database disposable và fake provider;
không phải tài khoản hay kết quả đo thật. Điều hướng bằng các nút/router hiện có trên thiết bị; không thêm route hoặc
endpoint cho bản production. Không có fake switch
trong app production. Thông tin chưa có trong DTO không được tự tạo để làm đẹp UI.

## Handoff cho Gemini

- Các thay đổi về screen density dùng lại `AppColors`, `AppTypography`, spacing/radius.
- Compact header của `AppPage` là opt-in (`compact: true`); default giữ nguyên để không đổi
  các màn ngoài phạm vi. Theme/tab bar/brand components không đổi.
- Dùng disclosure Cupertino có sẵn trong package đã pin, không tạo design system mới.
- Giữ toàn bộ callbacks, widget identity keys, ownership/replay guards và DTO conditions.
- Before/after trên Pixel và kết quả analyze/tests/CI được báo theo exact PR HEAD;
  widget screenshots không được gọi là ảnh thiết bị.

## Nghiệm thu và bằng chứng

Pixel 5 API 33 (`emulator-5554`), 1080 × 2340; light/dark được đổi bằng setting
của app. Cài cập nhật debug APK cùng chữ ký bằng `adb install -r`, không uninstall,
reset AVD hay xóa dữ liệu. Trạng thái goal/active plan giữ nguyên sau khi mở app mới.

- Sáu màn ưu tiên: 12 ảnh trước từ UI main `a379d1b`, 12 ảnh sau từ source của PR,
  cùng tài khoản, goal, assessment và active plan synthetic. Ảnh PNG đi kèm UI tree.
- Bảy màn phụ: Profile, Account, Goal form, Goal history, Assessment history,
  Reassessment readiness và Login, mỗi màn light/dark (14 ảnh). Không lưu mục tiêu,
  bắt đầu assessment hay gọi OAuth khi chụp ảnh.
- Onboarding và launch intro: rà soát source cùng widget/startup regressions; chưa
  chụp lại Pixel trong lượt này. Fixture đang có goal nên không giả làm một lần
  onboarding tài khoản mới. Evidence M1 đã được bảo toàn, không coi là ảnh mới.
- Bộ ảnh trước/sau và ảnh audit được lưu ngoài Git trong `tmp/mobile-ui-refresh/`,
  kèm manifest SHA-256. `before/` là baseline; `after-final/` là APK cuối cùng;
  `after/` là vòng kiểm tra trung gian đã phát hiện màu Back cần sửa.

Quan sát trên cùng viewport: nút Home “Xem điều kiện đánh giá” bắt đầu ở y=1347
trước, y=957 sau. Heading “Lộ trình đang học” từ y=1878 xuống y=852; tên nhiệm vụ
Practice kế tiếp đã xuất hiện trong màn đầu. Đây là tọa độ ảnh Pixel có banner
SYNTHETIC, không phải chỉ số hiệu năng hay hiệu quả học tập. Nút Back cuối cùng dùng
foreground token theo theme; hai regression kiểm tra contrast > 4.5:1.

### Kiểm thử local

- Full Mobile: **615 PASS, 0 FAIL, 0 SKIP** (baseline main 607; thêm 8 test).
- Flutter analyze: PASS; Dart format `lib test`: PASS; debug Android APK: PASS.
- Ruff check và Ruff format theo scope backend-quality: PASS, không đổi Python.
- Bốn test compact header: light/dark, portrait 320 và landscape 844, text scale 2;
  hai test Back contrast; hai test disclosure/AI summary không phát sinh command.
- Regression hiện có vẫn kiểm tra auth/goal, publication/INSUFFICIENT, question
  identities, uncertain replay và cumulative attempts, cross-route ownership,
  plan confirmation, citations, practice feedback và assessment separation.
- Assertion provenance được giữ: test mở disclosure rồi kiểm tra đúng job,
  assessment, version/chunk IDs. Không bỏ assertion bảo mật để làm UI PASS.

CI bắt buộc giữ nguyên; lấy kết quả theo exact HEAD của Draft PR. Không thay đổi
workflow/sharding, dependency hoặc pubspec. Backend/API/RLS/controllers/repositories,
router, theme tokens, tab bar và toàn bộ engine không có diff.

### Giới hạn và handoff

Các ảnh là UI thật chạy trên Pixel với server/DB fixture cô lập và fake provider;
không chứng minh Auth/AI live, calibration hay usability trên người học thật.
Không gọi lại Embedding/Generation, không sửa gateway hoặc Cloud. Những nhiệm vụ
và số liệu có nhãn SYNTHETIC đến từ fixture M3 đã có, không thêm production switch.
Chưa build/kiểm tra iOS native trong lượt UI này.

Các màn phụ giữ presentation hiện có để không mở rộng thành redesign toàn app.
Gemini có thể tiếp tục polish chúng từ bảng audit; không có sửa đổi trong worktree,
theme hoặc shared component do Gemini quản lý. Thay đổi shared duy nhất là opt-in
`AppPage.compact`, default không đổi. Không tự merge PR UI này.

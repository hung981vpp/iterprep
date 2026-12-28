# Warm Editorial × Midnight Navy

Hệ thống thiết kế thống nhất cho `mobile/` (`AppColors`, `AppTypography`, `AppSpacing`, `AppRadius`, `AppMotion`) và `admin_web/` (`AdminColors`, `AdminTypography`, `AdminSpacing`, `AdminRadius`, `AdminMotion`). Mobile dùng Cupertino UI và **Google Sans** cho mọi chữ (kể cả tiêu đề); Admin Web dùng Kite và giữ **Be Vietnam Pro**. Hai app vẫn build độc lập với assets font riêng. Nguồn giá trị là `mobile/lib/core/theme/app_theme.dart` và `admin_web/lib/core/theme/admin_theme.dart`.

## Token (Stage 1)

Màu chia thành 5 vai trò tách biệt, không dùng một token đảo màu cho mục đích khác. Luôn gọi `AppColors.resolve(context, token)` / `AdminColors.resolve(context, token)` trước khi đưa vào `BoxDecoration`, `Border` hoặc `TextStyle`; token chưa resolve sẽ không theo theme tối.

| Nhóm | Token chính | Quy tắc |
| --- | --- | --- |
| Brand | `brandNavy`, `brandNavySurface`, `brandNavyBorder`, `brandCream`, `onBrandNavyMuted`, `brandTerracotta` | Midnight Navy luôn tối ở cả hai theme; không dùng làm màu chữ. |
| Surface / Border | `background`, `paper`, `surface`, `sidebar` (admin), `tint`, `inputSurface`, `codeSurface`, `line`, `borderStrong` | Chỉ làm nền và viền. |
| Foreground | `headingInk`, `ink`, `muted`, `kickerInk`, `codeInk`, `disabledInk` | Chỉ cho chữ/icon, không làm nền. |
| Interactive | `interactivePrimary`/`onInteractivePrimary`, `interactiveSecondary`/`onInteractiveSecondary`, `interactiveSecondaryBorder`, `primary`/`onPrimary`, `tabSelected`, `tabUnselected`, `tabIndicator`, `choiceSelectedFill`, `choiceSelectedBorder`, `disabledFill`, `disabledBorder` | Nút, tab, lựa chọn và trạng thái khóa; trạng thái khóa luôn khác trạng thái bật. |
| Semantic | `info`, `success`, `warning`, `error` (mỗi loại có `*Surface`, `*Border`) | Chữ/nền/viền phản hồi, đủ tương phản trên nền của chính nó. |

Màu chủ đạo sáng: nền kem `#F6F1E7`, giấy `#FFFCF7`, navy `#182338`, đất nung `#8C492D`. Theme tối: nền `#0F1623`, bề mặt `#182336`, primary `#E8AE8A`/`#EDB592`.

- **Typography**: `display` 30, `section` 20, `cardTitle` 17–18, `body`/`bodyStrong` 15, `code` 13.5, `caption` 12.5, `kicker` 11 (in hoa, giãn chữ 1.4), `button` 15; trọng lượng 400/600/700. Font đóng gói offline, giấy phép OFL.
- **Spacing**: bội số 4 (`xs 4`, `sm 8`, `md 12`, `lg 16`, `xl 20`, `xxl 24`, `section 28`, `page 32`).
- **Radius**: `sm 10`, `input 12`, `control 14`, `card 16`, `hero 20`, `pill 999`.
- **Motion**: `fast 160 ms`, `regular 220 ms`, `easeOutCubic`. `AppMotion.resolve` / `AdminMotion.resolve` trả `Duration.zero` khi bật Reduce Motion.

## Thành phần dùng chung

| Mobile | Admin Web | Ghi chú |
| --- | --- | --- |
| `PreviewLabel` (emblem navy + wordmark `IterPrep`) | `AdminMasthead` | Thống nhất nhận diện; không còn nhãn “BẢN MẪU”. |
| `PaperCard` | `Paper` | Thẻ giấy, theo theme sáng/tối. |
| `ActionButton` | `AdminButton` | Primary, secondary, disabled, busy. |
| `Notice` (`NoticeTone`) | `FeedbackPanel` (`AdminNoticeTone`) | Info/success/warning/error. |
| `appFieldDecoration` | `adminFieldDecoration`, `LabeledField` | Ô nhập bật/khóa. |
| `StatusBadge` | `AdminStatusBadge` | Giữ nguyên chữ hoa/thường, không `toUpperCase()`. |
| `CodePanel` | `AdminCodeBlock` | Khối mã/truy vấn. |
| `ChoiceCard` | `AdminChoiceCard` | Chọn/chưa chọn/khóa, có semantics. |
| — | `AdminThemeSelector` | Hệ thống → Sáng → Tối, mỗi lần nhấn đổi một mức. Dùng cho Admin, Content Expert và cổng đăng nhập/kiểm tra quyền. Không mở sheet vì `AccessGate` nằm trên Navigator của router. |

Admin Web theo `adminBrightnessProvider` (`null` = theo hệ thống); các thẻ, thanh bên và màn AI đều resolve token nên không còn thẻ trắng trong theme tối.

## Trợ năng và kiểm chứng

`design_system_test.dart` ở cả hai app kiểm tra tự động: tương phản WCAG AA (≥ 4.5:1 cho chữ, nút, khối mã và phản hồi; ≥ 3:1 cho viền chọn và chữ khóa); navy brand không đảo sáng; trạng thái khóa khác trạng thái bật; chữ phóng 2.0× không tràn ở 320–390 px và 1280 px; Reduce Motion cho `Duration.zero`. Ảnh chụp chỉ ghi ra khi đặt `ITERPREP_CAPTURE_SCREENSHOTS=1`, vào `tmp/stage1-screenshots/after` (đã bị gitignore). Các kiểm tra widget không thay thế thử TalkBack/VoiceOver, Dynamic Type và hiệu năng trên thiết bị thật.

## Thanh hệ thống Android (edge-to-edge)

Ứng dụng vẽ phía sau status bar và navigation bar, cả điều hướng cử chỉ lẫn ba nút.
`bootstrap.dart` bật `SystemUiMode.edgeToEdge`; `MainActivity.kt` gọi
`setDecorFitsSystemWindows(false)` ngay từ `onCreate` để không mất edge-to-edge khi
activity được tạo lại. `NormalTheme` (sáng và `values-night`) dùng thanh trong suốt và
nền cửa sổ `@color/app_background` (`#F6F1E7` / `#0F1623`), nên không còn dải nâu của
launch theme. `appSystemOverlayStyle(brightness)` chọn màu icon theo theme (tối trên nền
kem, sáng trên nền navy) và tắt contrast enforcement; `IterPrepApp` áp dụng ở gốc, splash
dùng icon sáng trên nền đất nung. `GlassScaffold` để `statusBarStyle` mặc định (`none`)
vì `GlassPage` ghi đè `SystemUiOverlayStyle` bằng thanh điều hướng đen đặc.

## Home: chỉ nói điều API mục tiêu chứng minh được

Home chỉ đọc mục tiêu đã lưu (goalRefreshProvider). API này không cho biết kết quả đánh
giá hay tiến độ học đang rỗng, nên Home không còn thẻ chỉ số tĩnh "—" / "Chưa có đánh giá" /
"Chưa có dữ liệu". Thay vào đó có hai thẻ điều hướng trung tính: **Hồ sơ năng lực** và
**Lộ trình học**, mô tả việc màn đích làm, không nêu kết quả. Mỗi màn đích tự tải và tự hiển
thị trạng thái của mình.

Trạng thái của mục tiêu vẫn tách rõ: đang đồng bộ ("Đang đồng bộ mục tiêu"), máy chủ trả
503 ("Máy chủ tạm ngưng (503)"), lỗi kết nối hoặc 5xx khác ("Lỗi kết nối máy chủ"), phiên cần
xác thực lại, và chỉ khi server trả danh sách rỗng mới hiện "Bạn muốn trở thành ai?". Chỉ đổi
phần hiển thị; controller, repository và provider giữ nguyên.
## Stage 2: trải nghiệm người học (Mobile)

Assessment, Competency, Learning / AI Agent, Practice, Reassessment, Comparison và History đã dùng token và thành phần Stage 1. Chỉ đổi phần trình bày; controller, repository, journal, CAS, single-flight, idempotency và các trạng thái loading/empty/insufficient/stale/error/unavailable giữ nguyên. Không có số liệu hoặc phần trăm suy ra trên thiết bị.

Thành phần mới dùng chung: `GoalContextCard` (mục tiêu + ngữ cảnh), `SessionHeader` (trạng thái phiên + số câu đã trả lời từ server), `InsetPanel` (khối lõm cho chỉ số, tiêu chí, trích dẫn), `Hairline` (đường kẻ ngăn nhóm) và `AppTypography.tabular` (chữ số cố định chiều rộng cho ước lượng, SD, số lượt, ngày giờ).

- **Assessment / Reassessment / Practice**: câu hỏi nằm trong một thẻ riêng, mã nguồn dùng `CodePanel`, phương án dùng `ChoiceCard` (có nhãn A/B/C, semantics chọn/khóa, Reduce Motion). Nút gửi đáp án tách khỏi nhóm "Điều khiển phiên" (tạm dừng, hủy, kết thúc), nên hủy nhầm khó hơn.
- **Competency**: mỗi kỹ năng một thẻ với `StatusBadge` (đạt / chưa đạt / chưa đủ bằng chứng), khối chỉ số gồm mục tiêu, ước lượng, SD và số lượt làm bằng chứng. Kỹ năng thiếu bằng chứng không hiện ước lượng. Không thanh tiến độ, không phần trăm.
- **Learning / AI Agent**: bản tổng quan lộ trình tách khỏi từng nhiệm vụ; mỗi nhiệm vụ có trạng thái, mục đích, tiêu chí và khối "Nguồn tham khảo" (vị trí, phiên bản nguồn, trích đoạn). Bản nháp chỉ kích hoạt qua thẻ "Xác nhận của người học" và hộp thoại xác nhận. Trạng thái yêu cầu AI dùng `StatusBadge` (đang chờ, đang xây dựng, thay thế, lỗi) kèm thông báo tương ứng.
- **Practice**: tóm tắt nhiệm vụ, gợi ý có nguồn, feedback có đáp án do server xác nhận, lời giải và nguồn; feedback luôn ghi rõ không phải kết luận năng lực.
- **Comparison**: hai cột "Lần gốc" và "Đánh giá lại" xếp chồng khi hẹp hoặc chữ lớn; chỉ hiển thị giá trị, SD, bằng chứng, chênh lệch và khoảng thiếu hụt do server trả về, giữ nguyên lời nhắc về độ bất định và giới hạn so sánh.
- **History**: `INITIAL` / `REASSESS` là nhãn riêng, kèm trạng thái phiên và ngày giờ `dd/MM/yyyy · HH:mm`; hàng đang xem được viền nổi bật; các thao tác phục hồi giữ nguyên.

`stage2_learner_experience_test.dart` kiểm tra mọi màn ở sáng/tối, 320 px, ngang, chữ 2.0× và Reduce Motion (không tràn bố cục), không có phần trăm suy ra, chọn phương án và `CodePanel`, tách nhóm điều khiển phiên, và các trạng thái trung thực. Ảnh fixture chỉ ghi ra khi đặt `ITERPREP_CAPTURE_SCREENSHOTS=1`, vào `tmp/stage2-screenshots/fixtures` (đã bị gitignore); ảnh emulator được chụp riêng. Admin Web sẽ được đồng bộ trực quan sau khi Phase 9B.6 (`feat/admin-functional-completion`) merge.

## Thanh điều hướng dưới

5 tab giữ thứ tự Trang chủ / Đánh giá / Ôn tập / AI Agent / Cá nhân. Ở cỡ chữ
thông thường, dùng `GlassTabBar.bottom` dạng pill nổi (cao 64, lề ngang 16);
mục đang chọn dùng `tabSelected`, mục nghỉ dùng `tabUnselected`, nền chỉ báo
dùng `tabIndicator`, status bar đồng bộ theo theme. Nhìn xuyên nền qua blur nhẹ,
chất lượng `standard`; không thêm hiệu ứng kính vào thẻ nội dung. `GlassScaffold`
quản lý lớp kính, GoRouter vẫn giữ state từng nhánh.

Có khoảng trống dưới nội dung và safe area để không che thao tác cuối trang.
Nhãn của package chỉ có một dòng; khi text scale trên khoảng 1.45, chuyển sang
`CupertinoTabBar` (có viền trên mảnh) cho phép nhãn xuống dòng thay vì thu nhỏ
chữ trợ năng. Respect Reduce Motion/High Contrast của package. Chưa có benchmark
profile để kết luận FPS hoặc mức dùng GPU.

## Màn mở đầu khi launch

Nền kem `#F5F0E7` nối từ launch screen native sang Flutter. Logo app đã duyệt
hiện dần, scale từ 82% về 100% với một nhịp nảy nhẹ; vòng viền đất nung tan dần.
Tên **IterPrep** và mô tả **Luyện phỏng vấn IT** xuất hiện nối tiếp, dùng
Google Sans như màn đăng nhập. Intro dài 1.1 giây, sau đó lớp mở đầu (logo,
chữ và nền) mờ dần trong 800 ms để lộ màn kế tiếp đã tải sẵn phía sau. Giữ app
đích được mount trong lúc intro chạy để giảm khựng ở frame đầu của chuyển cảnh.

Khởi tạo preferences/Auth chạy trong lúc intro hiện; chỉ mở app khi cả hai đã
sẵn sàng. Phiên hợp lệ mở `/home`, chưa có phiên mở `/login`; link đầu vào vẫn
do router thật xử lý. Không chạy intro lại khi resume từ trình duyệt OAuth.
Reduce Motion bỏ chuyển động và thời gian intro. Nếu khởi tạo lỗi, hiện nút
thử lại; nếu chậm, hiển thị trạng thái đang chuẩn bị, không dùng tiến độ giả.

Mã nằm tại `mobile/lib/app/startup*.dart`, asset tại
`mobile/assets/branding/app-logo-v1.png`. Đây là phần khởi động của app, không
thuộc feature Auth. Launch screen native chỉ tĩnh; animation chạy bằng Flutter.
Tham khảo [Flutter launch screen](https://docs.flutter.dev/platform-integration/ios/launch-screen)
và [xcross app resources](https://xcross.sh/docs/app-resources/).

## Màn chào mừng / đăng nhập

Theo ảnh tham chiếu người dùng cung cấp, màn `/login` có bố cục riêng: nền kem
`#F5F0E7`, minh họa lập trình viên với laptop và màn hình code trong căn phòng
có cửa sổ, ánh nắng, tường kem và cây xanh, tiêu đề sans đậm và mô tả căn giữa,
hai nút Google/GitHub dạng pill ở phía dưới. Không đưa viền chọn/dotted grid của
công cụ thiết kế trong ảnh mẫu vào app. Heading dùng Google Sans 28; các màn
khác cũng thống nhất dùng Google Sans.

Minh họa và logo đóng gói tại `mobile/assets/auth/` để dùng offline. Nguồn logo và
prompt imagegen được ghi ở README trong thư mục asset. Đây là tài nguyên giao diện
của app; file do người dùng upload vẫn dùng R2 theo kiến trúc dự án.

Giới hạn chiều rộng 440, có SafeArea và cuộn dọc cho màn thấp/chữ lớn. Nút Google
dùng nền dark `#131314` tương ứng bộ asset chính thức; nút GitHub nền trắng có viền
trong theme sáng, nền tối và logo trắng trong theme tối. Trạng thái OAuth, lỗi,
thử lại tiếp tục dùng controller hiện có. Sau đăng nhập, spinner giữ dưới hai
nút khoảng 650 ms và trong lúc đọc mục tiêu đã lưu: có mục tiêu thì vào trang
chủ, chưa có thì sang `/onboarding`; lỗi tải có nút thử lại và không bị coi là
tài khoản mới.

## Thiết lập mục tiêu lần đầu

`/onboarding` gồm ba bước: vị trí, cấp độ và công nghệ. Dùng cùng nền kem và
Google Sans với màn chào mừng, lựa chọn xanh sage, nút navy. Không có logo
hoặc nút “Để sau”. Tiến trình, tiêu đề, minh họa và cặp nút “Trước / Tiếp tục”
cố định; bước đầu vô hiệu hóa “Trước”, bước cuối đổi “Tiếp tục” thành “Hoàn tất”.
Chỉ vùng lựa chọn ở giữa cuộn dọc. Màn thấp/chữ lớn dùng tiêu đề gọn
và ẩn minh họa trang trí để giữ vùng lựa chọn sử dụng được.

Minh họa hai người phỏng vấn nền trong suốt nằm chìm bên phải tiêu đề,
cùng nét gouache tông ấm với ảnh chào mừng. Opacity 48% sáng/65% tối, rộng 216 px,
fade mép trái/dưới. Mép phải nằm trong khung tiêu đề (dịch trái 24 px so với bản
trước) để không cắt ngang nhân vật bên phải. Ảnh không nhận tương tác hay thêm
nội dung VoiceOver. Decode giới hạn 480 px.
Thẻ lựa chọn dùng padding 16 px, icon nền 42 px, nhãn 16 px và mô tả 12 px;
khoảng cách thẻ 12 px. Chiều cao tự tăng theo nội dung/cỡ chữ hệ thống.

Đổi bước dùng slide ngang 340 ms: Tiếp tục đi từ phải sang trái, Trước đi ngược
lại. Thanh nút phía dưới đứng yên; bước đang rời đi không nhận tương tác hoặc
VoiceOver. Thanh tiến trình đứng cố định riêng, phần màu lấp đầy đoạn kế tiếp
từ trái sang phải khi Tiếp tục và thu lại khi Trước (340 ms). Reduce Motion bỏ
cả hai hiệu ứng. Đã xác minh trên Android Emulator ngày 10/12/2026 bằng ảnh giữa
chuyển cảnh `tmp/iterprep-progress-mid.png` và `tmp/iterprep-progress-back-mid.png`;
10 test onboarding và analyzer qua.

GlassScaffold/GlassButton dùng quality standard; clear glass giữ màu navy/sage,
viền mỏng và chuyển động nhẹ. Reduce Motion bỏ scale/chuyển động chọn. Cả sáng,
tối và cỡ chữ lớn được kiểm tra. Chỉ bước công nghệ lấy khung đã công bố; không
tạo khung giả, không lưu lựa chọn đang nháp như một mục tiêu đã xác nhận.

## Nguồn dữ liệu vị trí onboarding — 10/12/2026

Danh sách vị trí lấy từ `/v1/catalog/roles`: tên và thứ tự do API/DB trả về,
không đóng khung trong 5 enum của client. Có spinner khi tải, thông báo rỗng,
lỗi kèm Tải lại; chỉ bật Tiếp tục khi vị trí đã chọn có trong dữ liệu server.
Mở lại màn sẽ lấy danh sách mới. Icon/mô tả là trang trí theo code, code mới
vẫn hiển thị với icon mặc định. Cấp độ Intern/Fresher là phạm vi sản phẩm;
bước công nghệ tiếp tục chỉ dùng khung đã công bố.

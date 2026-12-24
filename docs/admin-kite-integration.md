# Admin Web — Kite UI

Admin Web sử dụng trực tiếp package `kite_ui` từ
[Colorlib Kite](https://github.com/ColorlibHQ/kite-flutter-admin-dashboard/tree/a208119a4fb2adfcf8b3d243c5bd2bc56b09e1e4/packages/kite_ui),
commit `a208119a4fb2adfcf8b3d243c5bd2bc56b09e1e4`, theo MIT.
Source nằm ngay trong `admin_web/packages/kite_ui`; không cần checkout riêng khi build.
`packages/kite-upstream.json` ghi hash upstream và bản local của 23 file.
Sáu import legacy Material có chú thích analyzer cho Flutter 3.50. Riêng ba file
button/input/tokens có chỉnh mật độ control desktop theo yêu cầu owner; hash local,
hash upstream và nội dung patch được ghi riêng. Assertion upstream giữ nguyên.
`data_table.dart` bổ sung cột thao tác dùng chung: tiêu đề và nút ba chấm căn giữa,
chiều rộng 112 px không co giãn theo cột dữ liệu. Menu Kite có thể dùng callback mở
mặc định hoặc menu hiện có của từng màn hình, không tạo thêm cột mở riêng.
`card.dart` xếp tiêu đề và nhãn phụ theo chiều dọc khi vùng chứa hẹp hoặc chữ lớn;
hash upstream/local và patch được ghi trong manifest như các chỉnh sửa trên.

### Drawer chi tiết

Chi tiết khung, câu hỏi, kiểm duyệt và các bản ghi AI mở bằng drawer bên phải,
giữ URL trực tiếp và danh sách phía sau. Đóng bằng X, Escape, nền tối hoặc Back
trở về danh sách; bộ lọc đang nhập được giữ lại. Chi tiết danh mục, tài khoản,
nguồn và bản ghi quản trị dùng ShadSheet bên phải. Tất cả drawer giới hạn tối đa
50% chiều rộng màn hình, kể cả màn hẹp; nội dung xuống dòng và cuộn dọc.
Form tạo/sửa vẫn mở riêng, menu sửa bản nháp khung dùng `/frameworks/:id/edit`.
Không thay hợp đồng API, quyền, lệnh ghi hay điều kiện công bố; các xác nhận thao
tác vẫn là hộp xác nhận. Kiểm tra bằng fixture synthetic, không dùng Computer Use.

Kiểm tra local: toàn bộ 261 test Admin PASS; 9 regression drawer kiểm tra URL,
giữ bộ lọc, các cách đóng và giới hạn 50% PASS. Analyzer PASS, ảnh fixture sáng/tối
đã đối chiếu. Build và preview chỉ cập nhật output local; không deploy production.

## Thành phần đã nối

- Shell theo Kite: sidebar, topbar, menu tài khoản, bottom navigation trên màn hẹp,
  chuyển nhanh Ctrl/Cmd+K và system/light/dark.
- Logo sidebar/auth/favicon là logo IterPrep gốc, bundle từ entry R2 hiện có
  `mobile/assets/branding/app-logo-v1.png`; không dùng icon tam giác của Kite.
  CI thêm đúng entry dùng chung vào bước restore, không upload hay đổi manifest.
- Dùng `KiteButton`, `KiteCard`, `KiteInput`, `KiteField`, `KiteSwitch`, `KiteAlert`,
  `KiteBadge`, `KiteStat`, `KiteStatGrid`, `KiteMenu`, `KiteAvatar` và `KiteTooltip`.
  Textarea/dialog sử dụng shadcn qua import của Kite.
- Khung năng lực và câu hỏi dùng `KiteDataTable` trên desktop; màn nhỏ dùng card.
  Bảng chỉ đọc, không sort/reorder phía client; nút mở giữ exact ID từ server.
  Câu hỏi giữ cursor pagination backend, không dùng paginator local của template.
- Các bảng Danh mục, Khung năng lực, Câu hỏi, Quản trị và AI dùng duy nhất một cột
  **Thao tác**. Xem/sửa/xóa và các lệnh đặc thù nằm trong menu ba chấm; giữ nguyên
  điều kiện quyền, trạng thái, xác nhận và revision hiện có. Không thêm thao tác
  xóa cho loại bản ghi chưa được backend hỗ trợ.
- Biểu mẫu, kiểm duyệt, release luyện tập, nguồn, phản ánh, tài khoản, audit và AI
  settings tiếp tục dùng repository/controller và hợp đồng backend IterPrep.
- Giữ Be Vietnam Pro và tiếng Việt. Theme Slate của Kite; chữ muted sáng dùng
  Slate 600 để giữ tương phản AA trên nền muted. Stat tile tự đo chiều cao khi tăng chữ.

Supabase PKCE, namespace phiên `tn247.admin.*`, callback, access gate, Admin/Expert,
revision, impact preview, idempotency và secret clearing giữ nguyên. Template auth,
mock repository, demo credentials, thống kê mẫu và role system của Kite không được
đưa vào ứng dụng. Tổng theo trạng thái chỉ cộng các counts backend đã trả về;
không suy chi phí từ reservation hoặc tự tạo trend/chart khi chưa có dữ liệu.

## Chạy và kiểm tra

Tại repo chính, dùng `scripts/debug-admin.ps1` như trước; URL local là
`http://localhost:8081`. Không đổi file cấu hình đã được cấp. API và quyền truy cập
vẫn cần sẵn sàng độc lập; giao diện hiển thị lỗi thật nếu module backend thiếu kết nối.

```powershell
. E:/DATN/xcross/portable-env.ps1
cd admin_web
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
cd ..
powershell -ExecutionPolicy Bypass -File scripts/build-admin.ps1 -Target local
```

Preview `scripts/preview-admin.py` chỉ đọc `admin_web/build/web-local`.
Production dùng `scripts/build-admin.ps1 -Target production`, file cấu hình riêng
`admin_web/config/production.json` và output `admin_web/build/web-production`.
Đóng gói/deploy từ output production; không dùng `build/web` dùng chung. Hai build
chạy lần lượt trong cùng checkout; các output và cấu hình không ghi đè nhau.

shadcn 0.57.4 dùng deferred imports cho localization. Flutter 3.50.2 từ chối
`--web-content-hash` với deferred imports; build dùng tên file thường.
Preview hiện có chỉ cache immutable file có hash, các file thường revalidate.
Khi triển khai cần giữ cả deferred chunks và chính sách cache tương ứng;
chưa triển khai web/VPS trong thay đổi này.

Các regression upstream được gọi qua `test/app/kite_package_test.dart`, nên job
`flutter (admin_web)` hiện có chạy cả chúng. Không đổi workflow CI.
Kiểm thử Admin bao gồm quyền truy cập, secret masking/clearing, CAS, pending replay,
confirmation, responsive 375/844/1440, chữ lớn, reduced motion và theme sáng/tối.
Ảnh trong `tmp/admin-kite/screenshots` chỉ dùng synthetic API fixtures, không chứng
minh Cloud/backend live đã hoạt động. Không có fixture switch trong bản chạy thật.

Toàn bộ thay đổi thực hiện trực tiếp ở `E:\DATN\InterPrep\admin_web`, nhánh
`feat/admin-kite-integration`. Phần UI chưa commit trước đó đã được giữ lại và kiểm
thử baseline 111 PASS; bản source gốc có snapshot ignored trong `tmp/admin-kite`.
Không sửa worktree Gemini, mobile, backend, `.env`, `.vscode` hoặc dữ liệu Cloud.

## Kết quả local

- 126 PASS, 0 FAIL, 0 SKIP: 111 regression Admin trước tích hợp, 3 regression Kite
  integration và 12 assertion component upstream.
- `flutter analyze --no-pub`, format và lockfile enforcement PASS.
- Web release build PASS. Lần dùng `--web-content-hash` FAIL đúng giới hạn deferred
  imports nêu trên; lệnh build được cập nhật bỏ flag này, không patch thư viện.
- Preview `/` và `/auth/callback` HTTP 200, `Cache-Control: no-cache`.
- 23/23 hash upstream/local và MIT attribution đã đối chiếu; ảnh light/dark,
  narrow/tablet, command palette và auth dùng fixture synthetic.
- Chưa xác nhận lại đăng nhập và từng module với backend live; chưa deploy.
  GitHub Actions lấy theo exact HEAD của Draft PR, không suy từ kiểm thử local.

### Sửa cuộn con lăn cả trang

`AdminPage` dùng `AdminScrollView` để nội suy nấc con lăn trong 160 ms, cộng dồn
các nấc liên tiếp và đổi hướng từ vị trí hiện tại. Dùng ticker của ScrollPosition,
không polling/timer hoặc rebuild cả trang cho mỗi frame. Bảng và ô nhập bên trong
vẫn được Flutter pointer-signal resolver ưu tiên; không xử lý lại cùng một sự kiện.
Touchpad, kéo cảm ứng, bàn phím, cuộn ngang/phím bổ trợ giữ đường native.
`disableAnimations` dùng cuộn tức thời. Pointer-down dừng animation; rời màn hình
giải phóng controller. Không thay dependency hay component Kite.

Hồi quy sau sửa: **135 PASS**, gồm 9 case cuộn (nội suy, cộng dồn/đảo chiều,
hai biên, reduced motion, trackpad, scrollable lồng, touch/bàn phím, dispose và
pointer-down). Analyze PASS. Đây là xác nhận hành vi theo frame trong widget tests,
không phải đo FPS thực tế của trình duyệt hoặc kết luận mọi thiết bị đã mượt.

### Chuyển mục trong Admin

Theme route thay zoom/slide mặc định bằng fade-through 160 ms: nội dung cũ mờ
trong 20% đầu, nội dung mới hiện trong phần còn lại để tránh chữ hai trang chồng
nhau. Sidebar/topbar không chuyển vị trí; nền mục được chọn đổi màu trong 160 ms.
`disableAnimations` hiển thị nội dung ngay và tắt animation nền mục chọn.
Chỉ đổi presentation theme, không thay route key, navigator, controller, cache hoặc
cách lưu biểu mẫu. Không dùng AnimatedSwitcher giữ thêm một bản màn hình cũ.

### Bố cục bảng theo màn Orders của Kite

Ngân hàng câu hỏi, hàng đợi kiểm duyệt, khung năng lực, kỹ năng và công nghệ dùng
thanh tìm kiếm/bộ lọc/thao tác phía trên, bảng chiếm phần chiều cao còn lại và footer
phía dưới. Dùng trực tiếp `KiteDataTable`; bỏ tiêu đề và card lặp trong vùng desktop,
giữ logo IterPrep. Viewport hẹp, thấp hoặc chữ lớn giữ bố cục card cuộn được.

Ngân hàng câu hỏi và kiểm duyệt giữ cursor backend, key bộ lọc và ID mở chi tiết.
Footer chỉ ghi số câu trên trang hiện tại và số trang đã đi tới; không suy tổng số
bản ghi/số trang từ một page. Ba danh mục còn lại hiển thị số mục sau bộ lọc từ danh
sách API hiện có. Không thêm nút Export hoặc thao tác chưa được backend hỗ trợ.

Hồi quy local sau thay đổi: **137 PASS, 0 FAIL, 0 SKIP**; analyze và format PASS.
Bao gồm kiểm tra mở đúng ID của bảng kỹ năng/công nghệ, quyền, theme sáng/tối,
viewport nhỏ và chữ lớn. Ảnh vẫn là fixture synthetic; không thay backend, API,
phân quyền, dữ liệu hoặc component vendored của Kite.

### Bố cục thêm và sửa nội dung

Các màn kỹ năng/công nghệ, khung năng lực, câu hỏi, nhập nguồn và cấu hình AI
dùng `AdminEditorPage`: header theo Kite, nội dung chiếm chiều rộng khả dụng và
cột hướng dẫn 280 px khi vùng nội dung rộng từ 1400 px. Khi hẹp hoặc chữ lớn,
hướng dẫn chuyển xuống dưới form; trường nhập giữ controller và dữ liệu đang soạn.
Đây là composition trình bày, không thêm state, repository hoặc hợp đồng API.

Kỹ năng/công nghệ đặt mã và tên cùng hàng khi đủ chỗ, có placeholder và xem trước
tên hiển thị; mã cũ vẫn khóa. Footer `AdminEditorActions` phân tách phần nhập với
Hủy/Lưu và hành động xem trước hiện có. AI giữ clear-secret khi hủy, quyền, preview
và xác nhận nhạy cảm. Không lưu tự động hoặc gửi request khi thay bố cục.

Ảnh review synthetic được render qua widget tests vào
`output/research/admin-editor-layouts`, không dùng computer use. Kiểm tra gồm
light/dark, 375 px, landscape 844×390, desktop 1440/1920 và form đang có bản nháp.
Toàn bộ 252 test Admin PASS, analyzer sạch và build release local PASS.
Preview phục vụ đúng hash artifact local; artifact production không thay đổi.

### Skeleton cho trạng thái tải dữ liệu

Các vùng tải nội dung Admin dùng skeleton cùng token màu Kite: hàng/cột cho bảng,
thẻ cho danh sách, biểu mẫu, bố cục hai cột cho chi tiết câu hỏi,
ô thống kê cho tổng quan và dòng gọn cho
khôi phục phiên/kiểm tra tài khoản. Component thuộc IterPrep, không sửa package Kite
hoặc thêm dependency. Chỉ là hình giữ chỗ, không có dữ liệu hay thao tác giả.

Header bảng 44 px, hàng 46 px và vùng thao tác 112 px khớp component bảng.
Form rộng dùng hai cột cho các trường ngắn, thu về một cột trên màn hẹp.
Danh sách AI dùng đúng skeleton bảng/card; vùng thông tin phụ dùng dạng gọn,
không hiện form giữ chỗ cho mọi request. Khung nền/viền đứng yên; chỉ các hình giữ
chỗ chuyển opacity nhẹ trong 1,5 giây, tăng tương phản vừa phải ở theme tối.

Hiệu ứng dùng ticker, dừng khi TickerMode bị tắt; giảm chuyển động hoặc
accessible navigation hiển thị tĩnh. Nhãn tải dành cho trình đọc màn hình được giữ,
không công bố theo từng frame. Lỗi, danh sách trống và quyền bị từ chối giữ nguyên;
spinner ở nút lưu/command đang chạy vẫn ngăn thao tác lặp như trước. Không đổi
request, retry, cache hay vòng đời provider.

Kiểm tra local ban đầu: **141 PASS, 0 FAIL, 0 SKIP**; analyze, format và web
release build PASS. Bao gồm nhịp opacity, bật/tắt giảm chuyển động, dispose ticker,
bảng bị thu nhỏ, năm dạng skeleton trên hai theme và viewport 375/1440 với chữ 2×.
Regression tải → lỗi/trống/dữ liệu giữ nguyên, chỉ đổi assertion từ chữ nhìn thấy
sang nhãn accessibility. Ảnh review mới được render bằng widget test vào
`output/research/admin-skeleton-refresh`, gồm bảng/form/tổng quan/chi tiết sáng và
tối; không điều khiển trình duyệt và không dùng dữ liệu người dùng.
Đợt làm gọn skeleton: **248 test Admin PASS**, analyzer sạch và build local PASS.
Regression bổ sung kiểm tra mật độ/cột thao tác, nền card không pulse, TickerMode,
và AI tải → lỗi → thử lại → danh sách trống ở cả màn card và desktop table.

### Dropdown tài khoản trên topbar

Avatar ở góc phải topbar mở `KiteMenu` hiện có. Tên và vai trò nằm trong header
của dropdown, cùng kiểm tra quyền và đăng xuất có xác nhận; bỏ ô tài khoản ở cuối
sidebar. Desktop và mobile dùng chung vị trí trên topbar. Không thay kiểm tra quyền,
dữ liệu tài khoản hay cơ chế đăng xuất. Kiểm thử xác nhận vị trí trigger ở góc trên,
thông tin chỉ hiện khi mở menu, thao tác nằm trong viewport 375/1440 và Escape đóng menu.

### Hộp xác nhận

Hộp xác nhận dùng ShadDialog hiện có, rộng tối đa 440 px, bo góc 16 px, có biểu tượng
và phân cấp tiêu đề/mô tả rõ hơn. Responsive theo viewport; nội dung dài cuộn và nút
vẫn truy cập được khi chữ lớn. Đăng xuất có nhãn hành động riêng và màu trung tính;
các thao tác destructive khác giữ cảnh báo/nút destructive mặc định. Hủy, Escape
hoặc đóng dialog vẫn trả false; chỉ bấm nút xác nhận mới trả true. Không đổi command,
audit, quyền hoặc lifecycle. Ảnh review dùng fixture synthetic ở hai theme và chữ 2×.

### Đăng nhập Google

Màn đăng nhập dùng bố cục auth của Kite: logo IterPrep, card giữa trang rộng tối đa
400 px, tiêu đề/mô tả ngắn và một nút Google. Bỏ nút GitHub khỏi giao diện Admin,
bỏ eyebrow in hoa và thu nút theme còn icon. Khối auth căn giữa cả viewport, cuộn
được khi thiếu chiều cao. Loading, lỗi OAuth, thiếu cấu hình, phiên và kiểm tra quyền
giữ nguyên; không thêm email/password, đăng ký, demo hoặc API mới.

OAuth/PKCE, callback, adapter tương thích cũ và quyền server không thay đổi; không
sửa cấu hình Supabase hoặc thu hồi phiên hiện có. Kiểm tra local: **149 PASS,
0 FAIL, 0 SKIP**, analyze PASS; gồm Google single-flight, lỗi không cấp quyền truy
cập, thiếu cấu hình không dispatch và deep-link chưa đăng nhập không gọi API.
Ảnh sáng/tối desktop/narrow là synthetic; không tự mở OAuth live hoặc đăng nhập hộ.

Biểu tượng Google dùng nguyên các path/màu SVG từ HTML configurator trong
[Google Identity branding guidelines](https://developers.google.com/identity/branding-guidelines),
thay cho painter tự vẽ. Nguồn mã mẫu Google ghi Apache-2.0. SVG được khai báo inline
trong component và đọc bằng `SvgPicture` đã có qua shadcn; không thêm dependency,
request ảnh ngoài, file ảnh vào Git hoặc thay manifest 50 assets/R2. Logo không bị
tint theo theme; nút đã có nhãn Google nên SVG không tạo nhãn accessibility lặp.

### Màn khởi động web

HTML trước frame Flutter đầu tiên dùng logo IterPrep, Be Vietnam Pro và màu nền
Slate sáng/tối theo hệ thống. Thanh chờ indeterminate chỉ dùng CSS transform, tĩnh
khi giảm chuyển động; không hiển thị phần trăm hoặc thêm thời gian chờ. Giữ nguyên
listener `flutter-first-frame` để gỡ loader ngay khi Flutter vẽ; không đổi Auth,
bootstrap, route hoặc lưu trữ theme.

Web build PASS. Kiểm tra Edge cô lập: **4/4 PASS** gồm light, dark, viewport 375×320
với reduced motion và Flutter khởi động thật tự gỡ loader. Kiểm tra logo/font tải đủ,
không tràn màn và màu nền; chặn mọi request ngoài loopback trong browser nghiệm thu.
Console lỗi tải bootstrap trong ba ảnh loader là chặn có chủ đích để chụp HTML;
case cuối mở bootstrap local và xác minh event thật. Không chạy lại suite Dart cho
thay đổi chỉ HTML/CSS này; không suy kết quả backend/Auth live từ các kiểm tra đó.

### Dọn URL sau đăng nhập

Giữ callback PKCE `/auth/callback` theo origin local/production. Sau khi SDK xử lý
xong, thay history entry về root hash route trước khi GoRouter khởi động, không
để lại `/auth/callback#/frameworks`. Giữ route đang mở, phiên và history state;
không reload hoặc thêm history entry. Query/code/error chưa được SDK dọn và token
fragment không bị chuẩn hóa.

Admin **152 PASS, 0 FAIL, 0 SKIP**, analyze/format/web release build PASS. Edge
cô lập **4/4 PASS**: URL callback cũ + reload giữ trang; deep link bình thường;
PKCE synthetic trì hoãn vẫn giữ code trước exchange rồi giữ phiên qua reload,
không exchange lại; exchange thất bại giữ callback. Chặn mọi request tới Auth/API
thật trong kiểm tra browser. Bản sửa chưa deploy production.

### Loading đăng nhập và toast

Thông báo thao tác dùng `KiteToast` gốc, đặt góc trên và luôn có nút đóng. Áp dụng
cho Auth, lưu/duyệt câu hỏi, danh mục/khung, nguồn/ingestion, console và cấu hình
AI. Adapter trình bày `AdminToastNotice` chuyển thông báo state hiện có sang
toaster sau frame; không thêm bus/dependency hoặc thay hợp đồng request/quyền.
Toast không tự hiện lại khi rebuild/theme thay đổi; thông báo mới thay toast cũ
theo hành vi Kite. Đổi danh tính xóa toast đang hiện.

OAuth launch thành công chỉ hiện icon spinner nhỏ, có nhãn cho trình đọc màn
hình, không coi là đã có phiên. Nút Google vẫn cho phép thử lại sau khi đóng trang
provider; lúc dispatch vẫn single-flight. Lỗi launch/callback thật dùng toast. Hướng dẫn
cố định, empty/error page có recovery và báo cáo publication/readiness vẫn hiển
thị tại trang; không biến kết quả nghiệp vụ cần đọc thành thông báo thoáng qua.

Regression gồm bốn mức thông báo, hết hạn/đóng toast, rebuild, validation trước
ghi, retry Google, không gọi API khi chưa có phiên và fixture sáng/tối cho loading
và lỗi. Ảnh/log local ở `tmp/admin-kite`, không chứa phiên hoặc dữ liệu thật.

### Kiểm tra quyền tự động

Trong lúc chờ `/me`, màn hình chỉ có spinner nhỏ và “Đang kiểm tra quyền…”,
không logo, card, skeleton, mô tả kỹ thuật hoặc nút kiểm tra lại/đăng xuất.
Chỉ khi request thất bại hoặc không đủ quyền mới hiện recovery hiện có.
Giữ kiểm tra đúng account/role từ server; không mở nội dung quản trị khi đang chờ.
Local: 159 PASS, 0 FAIL, 0 SKIP; analyze, format và web release build PASS.
Regression giữ `/me` ở trạng thái pending để kiểm tra không có request nội dung
trước khi được cấp quyền, rồi kiểm tra success/error và ảnh fixture sáng/tối.

### Button và input gọn hơn

Desktop từ 640 px dùng button tối thiểu 36 px và input một dòng khoảng 36–40 px,
padding button ngang 12 px. Dưới breakpoint này giữ tối thiểu 48 px. Textarea vẫn
theo số dòng; control tự tăng chiều cao khi tăng cỡ chữ. Giữ nguyên font, palette,
focus, enabled/busy, validation và API. Đây là chỉnh density của IterPrep trên
component Kite hiện có, không phải thay phiên bản hoặc dependency.

Kiểm tra riêng đo kích thước, căn giữa placeholder/text/leading icon, chữ 2× và
toàn bộ assertion component upstream: 47 PASS. File provenance có 23/23 hash
local khớp; upstream hash và test gốc được bảo toàn.
Toàn bộ regression Admin sau chỉnh density: 163 PASS, 0 FAIL, 0 SKIP; analyze và
format PASS. Ảnh fixture sáng/tối được kiểm tra lại trên toolbar và biểu mẫu.

### Dropdown chọn đơn

Toàn bộ hộp `chooseValue` được thay bằng `AdminDropdown` neo tại ô chọn, dùng
`ShadSelect`/`ShadOption` qua export của Kite (cùng component với `KiteSelect`).
Mục đang chọn có checkmark bên phải; bấm ngoài/Escape đóng và không đổi giá trị.
Danh sách dài cuộn trong viewport, menu rộng tối đa 260 px; bỏ tiêu đề dialog và
nút Hủy. Áp dụng cho bộ lọc Khung/Câu hỏi/Console/AI và lựa chọn trong biểu mẫu,
rubric/decision chuyên gia. Biểu mẫu xử lý phản ánh, xác nhận nhạy cảm, preview
và command palette vẫn dùng dialog có mục đích riêng.

Giữ exact ID/code, callback cập nhật state, reset cursor, khóa khi busy và tất cả
confirmation trước mutation. Khi không có lựa chọn hợp lệ, dropdown bị vô hiệu.
Không thêm dependency hoặc đổi package Kite/backend/API. Regression thêm chọn
đúng giá trị một lần, checkmark, đóng không chọn, disabled, danh sách 50 mục/chữ
lớn trên viewport hẹp và query giữ search/reset cursor sau đổi cấp độ.
Toàn bộ Admin: 169 PASS, 0 FAIL, 0 SKIP; analyze/format PASS. Ảnh dropdown sáng/tối
được chụp và review bằng fixture cô lập, không gọi provider hoặc thay dữ liệu thật.

### Trạng thái trống có minh họa

Danh sách Khung năng lực dùng empty state giữa vùng nội dung: minh họa tài liệu/
kính lúp SVG gốc khai báo inline, tiêu đề và mô tả theo theme Kite sáng/tối.
Không có kết quả lọc cung cấp “Xóa bộ lọc” để xóa cả từ khóa và trạng thái; danh
sách thực sự trống dẫn tới biểu mẫu tạo nháp hiện có, không tự tạo dữ liệu.
Lỗi request vẫn giữ error/retry, không bị đổi thành trạng thái trống hoặc toast.
Hình trang trí được loại khỏi semantics; bố cục cuộn khi chữ lớn/viewport ngắn.
Không thêm file ảnh, dependency, request ảnh ngoài, sửa manifest hoặc object R2.
Kiểm tra local: 175 PASS, 0 FAIL, 0 SKIP; analyze/format PASS. Gồm desktop/mobile,
chữ lớn, xóa từ khóa/trạng thái, mở form không POST và không che lỗi API.

### Đồng nhất bộ lọc giữa các danh sách

Khung, Kỹ năng/Công nghệ, Câu hỏi/Kiểm duyệt, Console và danh sách cấu hình AI
dùng dropdown có cùng nhãn nhóm, icon và lựa chọn “Tất cả”. Danh mục bỏ công
tắc lọc riêng; Console dùng ô tìm kiếm Kite gọn cùng hàng với dropdown. Mã enum
gửi backend giữ nguyên, trạng thái Console hiển thị tiếng Việt.

Khi có bộ lọc hoặc từ khóa, có “Xóa bộ lọc” trên thanh thao tác và trong empty
state minh họa. Reset xóa cả nội dung ô nhập, query đã áp dụng và cursor về trang
đầu; hàng đợi kiểm duyệt vẫn cố định IN_REVIEW. Tab không có bộ lọc theo hợp
đồng API không được thêm bộ lọc giả. Danh sách rỗng dùng cùng component minh
họa; lỗi mạng/quyền và cảnh báo readiness vẫn giữ ý nghĩa và cách phục hồi riêng.

Không thêm xóa hàng loạt hoặc DELETE mới. Khung bản nháp vẫn có “Xóa bản nháp”
trong trang chi tiết, xác nhận và guard hiện có; bản công bố dùng ngừng sử dụng.
Kiểm tra local: 187 PASS, 0 FAIL, 0 SKIP; analyze/format PASS. 12 regression mới
kiểm tra reset search/status/purpose/cursor, giữ phạm vi review, clear từ khóa
chưa áp dụng và không phát sinh mutation. Chỉ thay UI/test, không đổi API/backend.

### Quản trị hệ thống theo bố cục Kite

Desktop Tổng quan dùng cùng nhịp 24 px và cách phối card của dashboard Kite gốc:
bốn thẻ số liệu chính, donut phân bố câu hỏi, bar theo trạng thái AI, đánh giá và
nguồn tri thức. Chỉ dùng số liệu server; không có đường xu hướng, tỷ lệ tăng trưởng
hoặc dữ liệu thay thế. Dữ liệu thiếu hiển thị chưa có số liệu; tổng bằng 0 không
dựng donut hoặc chia cho 0. Viewport hẹp/chữ lớn dùng danh sách số liệu dễ đọc.

Tài khoản, Nhật ký, lịch sử nhập, Nguồn và Phản ánh dùng bảng Kite desktop với
menu từng dòng, safe detail và cursor server; màn hẹp giữ card. Menu dùng lại
callback xác nhận/CAS/idempotency cũ, gắn đúng ID và bị chặn khi phiên thay đổi.
Chi tiết chỉ đọc không tạo mutation. Danh sách Provider, cấu hình và index cũng
dùng bảng; exact ID dẫn tới trang chi tiết hiện có. Tab AI bỏ card bọc menu và
banner kỹ thuật lớn; hướng dẫn xác minh gọn vẫn hiện cố định, chi tiết có tooltip.
Không thay đổi điều kiện activation hoặc phân quyền phía client/server.

Kiểm tra local: 197 PASS, 0 FAIL, 0 SKIP; Flutter analyze/format PASS. Gồm menu
account/CAS/confirmation/session fence, safe detail/cursor, exact AI ID, deny Expert
và chart từ số liệu server/zero counts. Ảnh fixture sáng/tối và viewport nhỏ được
kiểm tra; chưa xác nhận lại kết nối Operations thật hoặc deploy UI production.
Package Kite giữ nguyên 23/23 hash local; không đổi backend, API, dependency hay DB.

### Thông báo và lỗi tải dữ liệu thống nhất

`FeedbackPanel` dùng chung đã bỏ alert viền đỏ kéo ngang. Lỗi tải có callback
retry hiển thị `AdminErrorState`: minh họa kết nối SVG inline theo theme, tiêu đề,
thông điệp an toàn nguyên gốc và nút “Thử lại” cùng một khối. Không có kết quả
trống thay thế lỗi, không retry tự động hoặc che lỗi quyền/kết nối. Bố cục cuộn
ở viewport ngắn/chữ lớn; minh họa loại khỏi semantics và thông điệp lỗi có live region.

Hướng dẫn cố định và kết quả nghiệp vụ khác dùng nền nhẹ, icon theo mức độ và
đọc được toàn bộ nội dung; giữ callback phục hồi khi có. Thông báo thao tác vẫn
dùng KiteToast. Không thêm dependency, ảnh ngoài/R2 hoặc thay đổi API/backend.
Regression kiểm tra exact GET retry, không mutation, không lộ trace, dữ liệu lỗi
khác empty state, warning giữ tiêu đề/nội dung và chữ lớn/viewport ngắn. Ảnh lỗi
Tổng quan, Khung và AI được kiểm tra bằng fixture cô lập cả sáng/tối.
Kiểm tra local của thay đổi này: 203 PASS, 0 FAIL, 0 SKIP; analyze/format PASS.

### Avatar Google trong Admin

Menu tài khoản lấy `avatar_url` từ `/me`; bảng/card Tài khoản và quyền lấy
`avatar_url` từ projection `console_read('accounts')` đã kiểm tra quyền Admin.
Migration `20261221090000_admin_account_avatars.sql` chỉ bổ sung trường ảnh:
đọc `avatar_url` hoặc `picture` từ metadata của đúng Auth user, giới hạn URL
HTTPS trên `lh*.googleusercontent.com` và độ dài 2048. Không trả metadata khác,
không thêm quyền Auth cho runtime, không thay đổi dữ liệu hoặc quyền người dùng.
`CREATE OR REPLACE` giữ owner/ACL/search_path của Console hiện có.

Giao diện dùng `KiteAvatar` gốc qua `AdminAvatar`, giữ chữ viết tắt khi thiếu ảnh,
URL không hợp lệ hoặc tải ảnh lỗi. Ảnh gắn theo exact account ID, đổi phiên không
hiển thị lại ảnh tài khoản trước. Không dùng ảnh như bằng chứng định danh/phân quyền.
Regression ảnh dùng HTTP fixture offline; không gọi Google hay provider thật.

### Biểu mẫu tạo và chỉnh sửa

Bố cục tham khảo trực tiếp Forms và Resource Form của Kite tại commit đã ghim:
nhãn ở ngoài input, card với tiêu đề rõ, form đơn giản giới hạn chiều rộng và
nhóm trường cạnh nhau khi đủ chỗ. Không thay palette, typography hoặc package.

- Nhập nguồn: hai cặp card cho xuất xứ/phạm vi và Markdown/cấu hình chỉ mục;
  placeholder và hint thay cho nhãn kỹ thuật dài. Điều kiện sử dụng, policy,
  permit, quota và xác nhận dùng Embedding vẫn được giữ; không có default vận hành.
- Câu hỏi: tách phân loại khỏi đề bài; các phương án và nguồn tham khảo xếp hai
  cột trên desktop. Giữ nguyên option ID, controller, đáp án đúng và gửi kiểm duyệt riêng.
- Khung năng lực: card kỹ năng chia cột; draft giữ nguyên trọng số, theta, trạng thái
  bắt buộc, CAS và publication checks. Kỹ năng/công nghệ dùng form gọn tối đa 760px.
- Form AI: dùng nhãn/hint Kite và nhóm trường responsive; giữ field key, obscure,
  giới hạn đầu vào, xóa secret khi lỗi/đổi phiên, impact preview và xác nhận thao tác.

`AdminFormGrid` chỉ lo bố cục, tự xếp dọc ở màn hẹp hoặc cỡ chữ lớn. Header form
nhỏ gọn, canh đầu vùng nội dung; trang danh sách không đổi. Không thêm endpoint,
đổi repository/controller, payload, database hay quy trình quyền.
Regression fixture kiểm tra chuyển desktop ↔ mobile vẫn giữ đúng controller và
nội dung đang nhập, GET-only khi xem form và ảnh nguồn/câu hỏi sáng/tối.

### Thao tác trên từng bản ghi

Danh mục Kỹ năng/Công nghệ có menu `…` để xem chi tiết chỉ đọc hoặc chỉnh sửa;
icon bút mở form sửa, icon mắt dùng cho xem. Chi tiết giữ exact ID, mã, mô tả và
hiểu nhầm; đóng quyền hiển thị dữ liệu cũ khi phiên thay đổi. API danh mục chưa
hỗ trợ DELETE; ngừng sử dụng vẫn qua trạng thái đang hoạt động trong form sửa.

Khung năng lực có menu xem/sửa và xóa bản nháp ngay từ danh sách desktop/card.
Chỉ DRAFT có xóa: xác nhận trước, giữ kiểm tra phiên/single-flight hiện có và
DELETE với expected_revision qua ContentCommands. Bản đã công bố không hiện
xóa hoặc sửa trực tiếp; ngừng sử dụng giữ trong chi tiết với guard gốc.
Câu hỏi, AI và nội dung có lịch sử giữ workflow withdrawal/revocation hiện có;
không tạo endpoint DELETE mới. Xem ở bảng dùng mắt, sửa dùng bút, xóa dùng
thùng rác, cấp/thu hồi vai trò dùng khiên cộng/trừ, khóa dùng ổ khóa.

Tests fixture kiểm tra icon đúng thao tác, xem không ghi dữ liệu, xác nhận/hủy
xóa, exact revision, xung đột revision giữ dòng, ẩn xóa bản đã công bố và đổi
phiên vô hiệu hóa xác nhận/chi tiết cũ. Không xóa dữ liệu thật khi nghiệm thu UI.


Form khung năng lực dùng select đầy chiều rộng với nhãn tách riêng cho vị trí,
cấp độ và công nghệ; ba cột ở desktop và tự xếp dọc ở màn hẹp. Kỹ năng dùng một
card chung, badge số lượng, minh họa SVG trạng thái trống đã có của Admin và nút
thêm ngay bên dưới. Khi thêm kỹ năng, trọng số/theta xếp cạnh nhau, công tắc bắt
buộc và thao tác bỏ dùng icon riêng. Câu hỏi và form cấu hình AI cũng dùng select
đầy chiều rộng trong nhóm trường, còn bộ lọc danh sách giữ kích thước gọn.
Regression kiểm tra lựa chọn exact value, bản nháp/controller giữ nguyên khi resize,
form không tự phát sinh mutation và ảnh fixture khung trống/có kỹ năng sáng/tối.

Kiểm tra local sau cập nhật: Admin 217 PASS, 0 FAIL, 0 SKIP; analyze/format và
release web build PASS. Preview localhost:8081 trả đúng bytes index/JS của build
hiện tại, HTTP 200 và no-cache.
Không dùng Computer Use, không thay đổi backend hoặc dữ liệu thật.


### Chi tiết câu hỏi ưu tiên nội dung

Trang chi tiết dùng bố cục Kite hai cột: nội dung, phương án, giải thích và nguồn
ở cột chính; nguồn gốc, họ câu hỏi, tham số đo, thao tác và lịch sử ở cột phụ.
Trạng thái/cấp độ/phiên bản hiển thị một lần bằng badge. Cảnh báo RESEARCH luôn
hiện trước nội dung; không che provenance AI hoặc điều kiện đo lường.
Phương án giữ nguyên ID, đáp án, giải thích và nhãn hiểu sai dự thảo; đoạn code
có nền nhẹ, chọn/copy và cuộn ngang. Preview trong editor dùng cùng trình bày.

Màn hẹp/chữ lớn tự xếp dọc, giữ subtree của phiếu kiểm duyệt để không mất nhận
xét chưa lưu khi resize. Không đổi điều kiện Expert, CAS, payload, xác nhận
ngừng sử dụng, clone, lịch sử hoặc điều kiện phát hành luyện tập. Kiểm tra bằng
fixture synthetic; không đọc/sửa câu hỏi production khi nghiệm thu giao diện.

Kiểm tra local: Admin 218 PASS, 0 FAIL, 0 SKIP; luồng câu hỏi riêng 6 PASS;
analyze/format PASS. Fixture sáng/tối, màn hẹp với chữ lớn, cảnh báo nghiên cứu,
nguồn, giải thích và bản nháp kiểm duyệt được kiểm tra; không dùng Computer Use.

Release web build PASS; localhost:8081 trả HTTP 200, no-cache và đúng bytes
index/JS của build mới. Không deploy production hoặc thay đổi dữ liệu/backend.

Trang chi tiết câu hỏi dùng hết chiều rộng nội dung thay vì giới hạn 1360px;
chỉ giữ lề trang và khoảng cách hai cột. Fixture desktop 1920px kiểm tra cột
phụ chạm đúng lề phải; responsive và bản nháp kiểm duyệt giữ nguyên.

Kiểm tra cập nhật chiều rộng: 7 regression PASS, analyze/format/build PASS;
preview 8081 trả đúng index/JS mới, HTTP 200 và no-cache.


### Câu chữ Admin dễ hiểu

Rà các màn hình đăng nhập, menu tài khoản, Khung/Kỹ năng/Công nghệ, Ngân hàng
câu hỏi/Kiểm duyệt, Nguồn tri thức, Phản ánh, Tổng quan, Tài khoản, Nhật ký và
Cấu hình AI. Thay hướng dẫn pha tiếng Anh và từ dành cho lập trình viên bằng
tiếng Việt: nhóm câu hỏi, hiểu nhầm dự kiến, mức năng lực cần đạt, phiên bản,
điều kiện sử dụng, giấy phép, hạn mức giữ chỗ, dữ liệu tìm kiếm. Vai trò và lựa
chọn xử lý phản ánh hiển thị tiếng Việt; giá trị gửi lên máy chủ giữ nguyên.

Các mã UUID/SHA-256, tên mô hình/giao thức và khóa JSON bắt buộc nhập vẫn giữ
chính xác, có nhãn/hướng dẫn giải thích. Không dịch hoặc sửa nội dung câu hỏi,
đáp án, giải thích, nhãn hiểu nhầm do tác giả nhập, mã định danh và kết quả đo.
Thông báo tiếp tục phân biệt nghiên cứu với đánh giá chính thức, duyệt nội dung
với đủ điều kiện đo, kiểm thử mô phỏng với dịch vụ thật và hạn mức với chi phí.
Không đổi quyền, payload, CAS, idempotency, tiêu chí duyệt/phát hành hoặc thuật toán.

Kiểm tra local: Admin 218 PASS, AI kiểm tra lại sau hai chỉnh sửa câu chữ cuối
25 PASS; analyze/format/release build PASS. 71 mã trường cấu hình AI và các mã
lựa chọn giữ nguyên; test quyền, payload, ngân sách, CAS/idempotency giữ assertion.
Ảnh fixture câu hỏi/form sáng-tối đã kiểm tra. Bundle chứa đúng câu chữ cuối;
preview 8081 trả HTTP 200, no-cache và đúng bytes index/JS. Không dùng Computer Use,
không đổi dữ liệu hoặc deploy production.


### Nhớ chế độ giao diện khi tải lại

Lưu riêng lựa chọn `light` / `dark` / `system` tại khóa trình duyệt
`iterprep.admin.theme.v1`, theo từng origin (local và production độc lập).
Khôi phục đồng bộ trước frame Flutter đầu tiên; màn khởi động HTML đọc cùng
khóa để tránh hiện sai màu. Chế độ hệ thống tiếp tục theo thay đổi của máy.
Không có dependency mới, không đọc/xóa khóa Auth hoặc lưu vào database.
Nếu storage bị chặn/đầy, app vẫn đổi giao diện trong phiên; dữ liệu không hợp
lệ quay về theo hệ thống. Giữ nguyên nút và chu kỳ đổi giao diện hiện có.

Kiểm tra: Admin 224 PASS (gồm 6 regression lưu/khôi phục, lỗi storage và chế độ
hệ thống), 7 case JS offline PASS cho startup và adapter web Dart đã compile.
Phân tích mã thư mục theme và test mới, format, release build PASS. Preview
8081 trả đúng index/JS mới, HTTP 200 và no-cache. Không dùng Computer Use;
chưa thao tác reload thủ công trên trình duyệt của người dùng.


### Hướng dẫn theo từng trang

Rê chuột lên nút `?` trên thanh công cụ mở popover Shad/Kite với phần giới thiệu,
Cách sử dụng và Bạn cần biết. Nội dung riêng cho 13 danh sách: khung năng lực,
kỹ năng, công nghệ, ngân hàng câu hỏi, kiểm duyệt, nguồn tri thức, phản ánh,
tài khoản, nhật ký, lịch sử nhập và ba danh sách cấu hình AI. Giữ nguyên
các màn hình không có nút này; không thêm endpoint hoặc thao tác dữ liệu.

Rời chuột khỏi cả nút và hướng dẫn sẽ đóng sau 250 ms; có thể di chuyển vào
hướng dẫn để đọc/cuộn mà không bị đóng ngay. Bấm hoặc dùng bàn phím vẫn mở
được. Đóng bằng Escape, bấm ra ngoài, nút X hoặc chuyển trang. Hộp hướng dẫn
cuộn được trên màn hình nhỏ/chữ lớn, căn trái, theo light/dark và giảm
chuyển động. Nội dung nhắc đúng quyền, phiên bản, điều kiện công bố và
chi phí ở đúng chức năng; đọc hướng dẫn không gửi thêm request.

Validation: 230 Admin tests PASS, including 6 contextual-help regressions;
targeted Dart analysis and format PASS. Synthetic widget screenshots reviewed
in light/dark; no Computer Use, hosted mutation or provider call.
Release web build PASS; preview 8081 serves exact new index/JS bytes, HTTP 200
and no-cache. Production deployment is outside this change.

Hover follow-up: 13 help/Kite tests and the light/dark responsive workflow
regression PASS; targeted analysis and format PASS. Source is edited directly
under `admin_web/lib/`; no temporary implementation or package patch.

Compact help: width capped at 340 px, 16 px padding, shorter steps and notes
across all 13 lists. Hover and dismissal stay unchanged. The 23 help/Kite/
responsive widget tests, targeted analysis and format PASS.

### Tổng quan cấu hình AI

Trang `/settings/ai` dùng card Kite cho cấu hình hiện tại, hai dịch vụ AI và
điều kiện sử dụng; quy tắc/ngân sách thu gọn bằng accordion Shad. Nút thêm
dịch vụ nằm đúng card, menu và đích điều hướng giữ nguyên. Trạng thái gắn
dịch vụ không được coi là xác minh hoặc sẵn sàng vận hành; lỗi đọc không
hiển thị như chưa cấu hình. Giữ cảnh báo khác thời điểm dữ liệu, toàn bộ
lý do chặn khác nhau và chi phí chưa xác định. Không thêm request hoặc lệnh.

Kiểm tra: 44 test AI/help/responsive PASS, gồm ba regression trạng thái và
điều hướng mới. Analyze PASS; ảnh widget sáng/tối đã kiểm tra bằng fixture
synthetic, không dùng Computer Use hoặc thay đổi backend/dữ liệu production.

Polish theo UI/UX Pro Max, Flutter layout và nguyên tắc composition của shadcn,
áp dụng cho API Flutter/Kite đã cài; không thêm React/CLI hoặc đổi design system.
Giữ Slate/Be Vietnam Pro, căn hàng header/trạng thái trên desktop, phân cấp CTA,
ngày giờ UTC dễ đọc và accordion cho chi tiết quy tắc. Tám case responsive
sáng/tối, dọc/ngang, chữ 1.5x và reduced motion PASS sau polish.

### Dashboard tổng quan

Làm lại `/overview` bằng stat/card/donut/bar của Kite: số liệu chính ở trên,
trạng thái ngân hàng cạnh các mục cần xử lý, ba nhóm đánh giá/nguồn/AI gom
vào một khối vận hành. Trạng thái trống dùng dòng ngắn thay ô biểu đồ lớn;
thời gian cập nhật hiển thị ngày/giờ UTC. Không dựng xu hướng hoặc chi phí giả.
Thiếu/sai số liệu hiển thị chưa biết, không chuyển thành 0. Lối tắt nội dung
chỉ hiện với Expert; máy chủ vẫn quyết định quyền. Không đổi API hoặc package.

Kiểm tra: 34 test console/Kite/feedback/responsive PASS, gồm hai regression
thiếu số liệu và lối tắt theo quyền; analyze PASS. Ảnh widget fixture sáng/tối
đã kiểm tra, không dùng Computer Use hoặc ghi dữ liệu production.

### Tài khoản và quyền

Hiển thị đủ projection tài khoản hiện có: avatar Google có fallback, tên,
quyền, trạng thái, mã đầy đủ và thời điểm `profiles.updated_at`. Bảng dùng
ngày gọn, tooltip/drawer có giờ UTC; không gọi đó là lần đăng nhập gần nhất.
Quyền hiển thị theo badge, ưu tiên Admin/Expert; thống kê ghi rõ chỉ trang
đang xem, không suy diễn tổng số tài khoản toàn hệ thống hoặc email/Auth.

Cột **Thao tác** dùng một menu ba chấm; chọn **Xem chi tiết** để mở drawer
Shad theo Kite, gồm nhận diện, thông tin
hồ sơ và mô tả ba quyền độc lập. Drawer chỉ đọc snapshot đã tải, không gửi
thêm request; đổi tài khoản/phiên hoặc mất quyền thì ẩn nội dung. Giữ nguyên
menu cấp/thu hồi quyền, khóa/mở khóa, CAS, xác nhận và idempotency.
Không đổi backend, migration, grants/RLS hoặc dữ liệu production. Email,
ngày đăng ký chưa có trong contract nên chưa hiển thị. Phần đăng nhập Mobile riêng
được bổ sung trên nhánh tiếp theo bên dưới, không dùng thời điểm cập nhật hồ sơ.

Kiểm tra: 45 test console/Kite/filter/responsive PASS; bốn case drawer gồm
màn hình 375px/chữ lớn/reduced motion, đổi tài khoản, phiên mới cùng người
và đăng xuất đều PASS. Analyze PASS; ảnh bảng/drawer sáng/tối được kiểm tra
bằng fixture synthetic, không dùng Computer Use.

### Đăng nhập gần nhất trên Mobile

Nhánh `feat/mobile-last-sign-in` (stacked trên PR #45) thêm cột **Đăng nhập Mobile**
và giờ UTC trong drawer tài khoản. `last_mobile_login_at` chỉ tính thông báo đăng
nhập mới từ Android/iOS; Admin, restore và refresh không tính. Thiếu/null/sai mốc
hiện **Chưa ghi nhận**, không suy diễn lịch sử. Profile `updated_at` giữ riêng trong
drawer. Menu **Thao tác**, CAS và kiểm tra phiên/quyền giữ nguyên.

Backend lấy danh tính/phiên từ JWT đã xác minh, database cấp thời gian; cùng phiên
không đẩy mốc lên khi gửi lại. Mobile không retry và không chặn Auth khi API ghi
nhận lỗi. Owner đã cho phép migration/deploy và cập nhật main. Cloud áp dụng migration
ngày 24/12/2026: 26/26; hash/count 48 bảng cũ không đổi; function giữ owner/ACL/search_path.
Không backfill lịch sử. Backup database/roles mã hóa tại
`E:\IterPrep-Backups\yfckoueypahwxajjhqmb-20261224T055828Z-admin-migration`,
có kiểm tra giải mã 2/2 và bản function cũ mã hóa để phục hồi.

Kiểm tra local: backend Auth/console 82 PASS; database PGlite 76 PASS; toàn bộ
Mobile 629 PASS, Admin 241 PASS. Ruff check/format và analyze cả hai ứng dụng PASS.
Sau khi khởi động Docker local, 129 native PostgreSQL test PASS, gồm hai kết nối
cùng ghi nhận một phiên. Database này disposable, chỉ bind loopback, không dùng
credential hay dữ liệu Cloud; không suy thành nghiệm thu đăng nhập Mobile thật.

Admin production sử dụng artifact source `8174295`, trỏ API HTTPS production;
index/JS qua HTTPS khớp hash build. Symlink release trước `7155ae0` giữ nguyên.
Backend vẫn phát hành qua Checks main → private GHCR digest → runtime deploy/health
và module probes hiện có; không bỏ điều kiện CI hoặc thay thiết lập billing.
Hash migration trong Git (LF): `b4b6a4d45a3986e5a09457015377821189f9d8696ebc1240c079182915a07d50`;
file Windows CRLF có hash `f79e5909bba23767f13bae9b960b52c4fce9f4a34b641bb0e9354129fb86dca0`.
Receipt ghi cả hai; SQL thực thi lấy nguyên nội dung blob Git, chỉ bỏ wrapper
BEGIN/COMMIT để runner kiểm tra và ghi registry trong cùng transaction.

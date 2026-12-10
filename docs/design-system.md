# Warm Editorial

## Thanh điều hướng dưới

5 tab giữ thứ tự Trang chủ / Đánh giá / Ôn tập / AI Agent / Cá nhân. Ở cỡ chữ
thông thường, dùng `GlassTabBar.bottom` dạng pill nổi (cao 64, lề ngang 16),
icon mục đang chọn tô đầy và màu đất nung; theme tối dùng màu primary sáng.
Nhìn xuyên nền qua blur nhẹ, chất lượng `standard`; không thêm hiệu ứng kính
vào thẻ nội dung. `GlassScaffold` quản lý lớp kính, GoRouter vẫn giữ state từng nhánh.

Có khoảng trống dưới nội dung và safe area để không che thao tác cuối trang.
Nhãn của package chỉ có một dòng; khi text scale trên khoảng 1.45, chuyển sang
CupertinoTabBar cho phép nhãn xuống dòng thay vì thu nhỏ chữ trợ năng. Respect
Reduce Motion/High Contrast của package, theme bridge giữ tiếng Việt/sáng tối.
Chưa có benchmark profile để kết luận FPS hoặc mức dùng GPU.

## Màn mở đầu khi launch

Nền kem `#F5F0E7` nối từ launch screen native sang Flutter. Logo app đã duyệt
hiện dần, scale từ 82% về 100% với một nhịp nảy nhẹ; vòng viền đất nung tan dần.
Tên **IterPrep** và mô tả **Luyện phỏng vấn IT** xuất hiện nối tiếp, dùng
Be Vietnam Pro như màn đăng nhập. Intro dài 1.1 giây, sau đó lớp mở đầu (logo,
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

Người dùng chọn hướng Warm Editorial tông ấm trong phiên làm việc ngày 08/12/2026.
Màu xanh lam trong ảnh UI/UX v1.0 không khóa giao diện hiện thực. Mã màn hình và
quy tắc nghiệp vụ vẫn được giữ để truy vết.

| Vai trò | Theme sáng | Theme tối mobile |
| --- | --- | --- |
| Nền | `#F7F4EE` | `#1D201C` |
| Bề mặt | `#FFFCF7` | `#282D26` |
| Chữ chính | `#302D28` | `#F6F0E5` |
| Chữ phụ | `#70685D` | `#C3BCAD` |
| Hành động chính | `#8C492D` | `#EDB592` |
| Thẻ mục tiêu | `#394B3F` | `#394B3F` |

Toàn bộ giao diện chỉ dùng **Be Vietnam Pro**, gồm cả tiêu đề, nội dung và nút;
phân cấp bằng cỡ chữ và các trọng lượng 400/600/700. Font đóng gói offline, có giấy phép OFL.
Hai app giữ bản font riêng để build độc lập. Chưa tạo shared package cho toàn bộ UI.

Khoảng cách theo bội số 4/8; nội dung mobile giới hạn độ rộng; dùng SafeArea, cuộn dọc,
nhãn cho nút và trạng thái bằng chữ. Điều khiển dùng Cupertino. Nội dung tính năng chưa
triển khai phải thể hiện trạng thái trống rõ ràng.

Theme tối hiện áp dụng cho mobile; admin khởi đầu với theme sáng. Các kiểm tra widget
không thay thế thử TalkBack/VoiceOver, Dynamic Type và thiết bị Android/iOS thực tế.

## Màn chào mừng / đăng nhập

Theo ảnh tham chiếu người dùng cung cấp, màn `/login` có bố cục riêng: nền kem
`#F5F0E7`, minh họa lập trình viên với laptop và màn hình code trong căn phòng
có cửa sổ, ánh nắng, tường kem và cây xanh,
tiêu đề sans đậm và mô tả căn giữa,
hai nút Google/GitHub dạng pill ở phía dưới. Không đưa viền chọn/dotted grid của
công cụ thiết kế trong ảnh mẫu vào app. Heading dùng Be Vietnam Pro 28;
các màn khác cũng thống nhất dùng Be Vietnam Pro theo lựa chọn mới nhất của người dùng.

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
Be Vietnam Pro với màn chào mừng, lựa chọn xanh sage, nút navy. Không có logo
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

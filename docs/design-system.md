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
Tên **Trắc Nghiệm 247** và mô tả **Luyện phỏng vấn IT** xuất hiện nối tiếp, dùng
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

Tiêu đề dùng Lora, nội dung dùng Be Vietnam Pro; font đóng gói offline và có giấy phép OFL.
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
công cụ thiết kế trong ảnh mẫu vào app. Heading dùng Be Vietnam Pro 28 thay cho
Lora trên riêng màn này; các màn khác giữ typography hiện có.

Minh họa và logo đóng gói tại `mobile/assets/auth/` để dùng offline. Nguồn logo và
prompt imagegen được ghi ở README trong thư mục asset. Đây là tài nguyên giao diện
của app; file do người dùng upload vẫn dùng R2 theo kiến trúc dự án.

Giới hạn chiều rộng 440, có SafeArea và cuộn dọc cho màn thấp/chữ lớn. Nút Google
dùng nền dark `#131314` tương ứng bộ asset chính thức; nút GitHub nền trắng có viền
trong theme sáng, nền tối và logo trắng trong theme tối. Trạng thái OAuth, lỗi,
thử lại và điều hướng về trang cá nhân tiếp tục dùng controller hiện có.

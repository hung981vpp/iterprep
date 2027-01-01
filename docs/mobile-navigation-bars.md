# App bar trên Mobile

Giai đoạn `feat/mobile-consistent-app-bars` xếp trên PR #83, commit `ba0a40d`.
Chỉ thay trình bày và điều hướng; không đổi dữ liệu, API, quyền hay cách chấm điểm.

## Các màn

| Màn | App bar |
| --- | --- |
| Trang chủ | Không có app bar riêng; logo IterPrep, chuông và lời chào nằm trong banner nâu cong, cuộn cùng nội dung |
| Đánh giá | Tên màn, lịch sử và tải lại như PR #83 |
| Ôn tập | Tiêu đề Ôn tập; lộ trình/nhiệm vụ và thao tác giữ trong nội dung |
| AI Agent | Tiêu đề Trợ lý AI; giữ riêng cách xử lý bàn phím và vị trí hội thoại |
| Cá nhân | Tiêu đề Cá nhân; giữ nguyên hồ sơ, tùy chỉnh và xác nhận đăng xuất |
| Hồ sơ năng lực, lịch sử đánh giá | Tiêu đề theo màn, Back |
| Mục tiêu nghề nghiệp, mục tiêu đã lưu | Tiêu đề theo màn, Back |
| Luyện tập, đánh giá lại | Tiêu đề theo màn, Back; không thực hiện thao tác nghiệp vụ khi bấm Back |
| Tài khoản, trợ giúp, thông báo | Tiêu đề theo màn, Back; bỏ tiêu đề Thông báo lặp trong nội dung |
| Đăng nhập | Tiêu đề Đăng nhập; chỉ có Back khi còn màn trước trong stack |
| Onboarding | Tiêu đề Chọn mục tiêu; Back trở về bước trước, không lưu mục tiêu thay người dùng |
| Kiểm tra mục tiêu lúc mở app | Tiêu đề Mục tiêu học tập; giữ retry/route hiện có |

Startup splash vẫn là màn chuyển tiếp toàn màn hình trước khi vào các route trên.
Dialog và action sheet giữ tiêu đề/điều khiển của chính chúng.

## Cách dùng chung

`AppPage` mặc định tạo `AppNavigationBar` từ `title` và `back`; vẫn nhận app bar
tùy chỉnh cho màn Đánh giá. Không còn nút Back thứ hai trong vùng cuộn.
Back trên màn con dùng lại pop khi có stack, hoặc về `/home` khi mở trực tiếp.
Màn gốc của tab không thêm Back. Onboarding dùng callback bước trước và vô hiệu
thao tác này trong khi lưu; không thay logic controller hoặc bản nháp.

App bar có nền đặc theo sáng/tối, đường phân cách mảnh, font Google Sans, safe
area và vùng chạm tối thiểu 48px. Tiêu đề tăng theo cỡ chữ hệ thống; thanh được
đặt ngoài vùng cuộn. Icon status bar giữ tương phản phù hợp từng nền.

Home giữ banner nâu chứa logo, chuông và lời chào, không thêm app bar cố định.
Banner cuộn/kéo làm mới cùng nội dung. Login và onboarding thu gọn phần
minh họa/heading trên viewport thấp để chừa chỗ cho app bar và thao tác chính.

## Kiểm tra và giới hạn

Regression bao gồm các tab chính, Back/deep link, safe area Home, kéo làm mới,
onboarding, đăng nhập, giữ vị trí hội thoại khi mở bàn phím và màn nhỏ/chữ lớn.
Toàn bộ Mobile ở bản thêm app bar **756 test PASS**. Sau khi giữ Trang chủ
không có app bar riêng: **48 regression Home/điều hướng PASS**, full Flutter
analyzer **PASS**. Đã xem lại preview Home sáng/tối; các preview fixture cho
login, hồ sơ, ôn tập và các màn nghiệp vụ giữ từ lượt kiểm tra trước.
Preview chỉ dùng fixture synthetic; bản cài Pixel dùng cấu hình development.
Không coi ảnh fixture hoặc kiểm tra Android là nghiệm thu native iOS.

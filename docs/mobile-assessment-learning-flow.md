# Mobile — từ đánh giá đến ôn tập

Phạm vi thay đổi này là trình bày và điều hướng trên Mobile. Không thay API,
thuật toán chọn câu/chấm điểm, tham số IRT, điều kiện công bố, migration hoặc
cấu hình AI. Nhánh phát triển xếp trên PR #82 (thanh điều hướng phẳng), tiếp tục
phụ thuộc PR #81; không gộp các giai đoạn thành một commit.

## Trước khi làm bài

- Mục tiêu là nhãn hai dòng kèm icon cờ nhỏ ở góc trái phía trên, không có
  nền/viền thẻ rộng. Minh họa vector sổ tay/la bàn và lời
  dẫn ngắn mở đầu bài làm; nút bắt đầu xuất hiện trước ba gợi ý bằng icon.
  Lưu ý thăm dò vẫn hiện; phần Về bài đánh giá mở thêm thông tin máy chủ,
  cách gửi đáp án và việc tạm dừng không gia hạn phiên. Không hứa số câu,
  thời lượng hoặc đánh giá thích ứng khi chưa có dữ liệu từ máy chủ.
- Minh họa chỉ trang trí, không biểu diễn điểm hay tiến độ. Hero hiện nhẹ bằng
  opacity/translate trong 280 ms một lần; giảm chuyển động tắt hiệu ứng này
  và xoay chevron. Google Sans/palette sáng tối giữ theo theme chung.
- Adapter giữ lại `code` của readiness trong model nội bộ, không thay contract
  HTTP. Chỉ `exploratory_ready` mới hiện lưu ý thăm dò trước khi bắt đầu;
  không hiện badge tên chế độ.
- Nút bắt đầu vẫn cần xác minh phiên hiện tại và readiness. Loading, lỗi hoặc
  yêu cầu chưa đồng bộ không được coi là chưa có phiên hay sẵn sàng bắt đầu.
- Chỉ thao tác bắt đầu của người dùng mới tạo bài làm. Giữ nguyên xử lý gửi lại
  cùng yêu cầu, xác nhận hủy/kết thúc, tạm dừng và khôi phục phiên.
- Màn Đánh giá có app bar cố định: tên màn bên trái, icon lịch sử/tải lại bên
  phải. App bar không cuộn cùng nội dung, có safe area, màu sáng/tối và font
  Google Sans; giữ nhãn trợ năng và vùng chạm 48px cho hai thao tác.

- Kéo xuống ở đầu màn để tải lại bằng CupertinoSliverRefreshControl. Kéo làm
  mới và nút reload cùng đọc lại readiness/phiên và chờ cả hai hoàn tất. Giữ
  chặn khi đang gửi/tải; lỗi được hiển thị và chỉ báo kéo luôn kết thúc.
  Không tự bắt đầu hoặc gửi đáp án khi làm mới. Màn gateway đánh giá lại
  tiếp tục dùng luồng riêng.
- Loading khi chưa có phiên nằm giữa viewport nội dung, phía dưới app bar
  và phía trên thanh tab. Khi đã có bài làm, giữ nội dung và chỉ báo tại chỗ.
  Loading toàn vùng không thay scroll view hoặc hủy thao tác kéo reload.

## Khi có kết quả

- Tách thẻ hoàn tất, phản hồi theo kỹ năng và bước tiếp theo. Thăm dò chỉ hiện
  số câu đúng/đã trả lời được máy chủ trả về; không có phần trăm năng lực, theta,
  kết luận đạt/chưa đạt hoặc thanh tiến độ suy ra từ số câu đúng.
- Kết quả hiệu chuẩn chỉ hiện khi `COMPLETED`, `CALIBRATED` và
  `result_available=true`. Bài đã hủy không có lối sang lộ trình.
- Khi bài làm thuộc mục tiêu hiện tại, **Xem bước ôn tập** mở `/learning` với
  goal ID chính xác. Chỉ kết quả hiệu chuẩn đã công bố mới được truyền thêm
  assessment ID. Kết quả thăm dò không được truyền như bằng chứng lập lộ trình.
- Bài thuộc mục tiêu cũ vẫn được giữ và đọc tại màn đánh giá, nhưng không có
  lối chuyển sang hồ sơ/lộ trình của mục tiêu hiện tại từ kết quả cũ đó.

## Vào Ôn tập

- Khi chưa có lộ trình đang học hoặc bản nháp, màn giải thích ba bước: đánh giá,
  xem đề xuất AI, xác nhận rồi học. Đây là hướng dẫn, không phải tiến độ đã đạt.
- Nếu thiếu kết quả đánh giá, có nút trở lại Đánh giá. Nếu lỗi do dịch vụ AI,
  không yêu cầu người dùng làm lại bài đánh giá để sửa lỗi dịch vụ.
- Mở màn hoặc chuyển từ kết quả không tự gọi AI, kích hoạt lộ trình hay ghi tiến
  độ. Lệnh tạo bản nháp, kiểm tra readiness và xác nhận vẫn dùng controller cũ.
- Luồng đề xuất AI/RAG bằng dữ liệu thật cần nghiệm thu riêng. Thay đổi giao diện
  này không biến kết quả thăm dò thành năng lực đã hiệu chuẩn.

## Kiểm tra

Căn giữa loading: 68 regression Assessment/shared page/điều hướng PASS; full
analyzer PASS. Kiểm tra đo tâm spinner theo viewport trong AppShell thật ở
cả sáng/tối; đã xem preview loading synthetic. Gesture refresh vẫn có regression.

Kéo làm mới trên `feat/mobile-assessment-pull-refresh` phụ thuộc PR #85 (`25f7b22`).
61 regression Assessment/điều hướng và full analyzer PASS. Kiểm tra gesture sáng/tối,
chờ hai lượt đọc, chặn refresh khi đang gửi và kết thúc loading khi mạng lỗi.

Màn mở đầu mới trên style/mobile-assessment-welcome phụ thuộc PR #84 (284ed62).
57 regression Assessment/điều hướng PASS; full analyzer PASS. Nút bắt đầu được
kiểm tra không bị thanh tab che trên 375px; mở/đóng chi tiết không tạo phiên.
Preview shell sáng/tối ở output/research/assessment-welcome là fixture synthetic.

Regression bao gồm readiness, gửi lại đáp án, pause/resume/cancel, scope mục tiêu,
điều hướng sang Ôn tập và việc không tự tạo lộ trình. Preview sáng/tối dùng fixture
synthetic; có kiểm tra màn nhỏ, xoay ngang, chữ 2x và giảm chuyển động.

Giao diện ban đầu: toàn bộ Mobile **755 test PASS**; `flutter analyze --no-pub`: **PASS**.
Bản rút gọn hai nút tiện ích thành icon: **42 test Assessment PASS**, gồm thao tác
tải lại qua nhãn trợ năng và các preview sáng/tối, màn nhỏ/chữ lớn đã có.
App bar cố định: **199 test Assessment/App/luồng người học PASS**, gồm kiểm tra
thanh không cuộn cùng kết quả và vùng chạm; full analyzer **PASS**.
Đây là kiểm tra phần mềm/fixture, không thay cho nghiệm thu AI/RAG thật hoặc iOS.

```powershell
cd mobile
flutter test --no-pub
flutter analyze --no-pub
```

Ảnh và log kiểm tra ở `output/research/assessment-flow` và
`output/research/learning-flow`, được Git ignore. Không đưa dữ liệu người dùng,
ảnh thiết bị, cấu hình local hoặc artifact build vào commit.

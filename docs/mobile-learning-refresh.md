# Mobile — thiết kế lại Ôn tập

Nhánh `style/mobile-learning-refresh` dựa trên PR #86 (`cdea0b3`). Chỉ thay
presentation; repository, controller, API, quyền và dữ liệu giữ nguyên.

## Trình bày

- Mục tiêu là icon cờ và hai dòng nhỏ căn trái, cùng phong cách màn Đánh giá.
- Khi chưa có lộ trình: minh họa vector sách mở, lời dẫn ngắn, thao tác chính
  và ba gợi ý quy trình. Trạng thái thiếu điều kiện vẫn giải thích đúng lý do;
  chỉ gợi ý quay lại Đánh giá khi readiness yêu cầu bằng chứng đánh giá.
- Yêu cầu tạo lộ trình vẫn là thao tác rõ ràng của người học. Bản nháp cần
  xác nhận riêng; không tạo, kích hoạt hoặc gọi AI khi mở màn.
- Lộ trình đang học có tổng quan số nhiệm vụ hoàn thành trên tổng nhiệm vụ.
  Chỉ đếm trạng thái COMPLETED của plan ACTIVE/còn dùng được. SKIPPED không
  được tính; bản nháp/lịch sử/plan không còn dùng được không có thanh tiến độ.
  Đây là tiến độ nhiệm vụ, không phải điểm hay mức năng lực.
- Timeline giữ thứ tự máy chủ. Bước IN_PROGRESS/còn hiệu lực có viền nhấn;
  icon sách, bút, bài đánh giá khớp loại nhiệm vụ. Nhiệm vụ hoàn thành có thể
  mở lại; đường dẫn và các scope goal/baseline giữ nguyên.
- Chi tiết phiên bản, yêu cầu AI, nguồn, nhiệm vụ đã xong và lịch sử dùng
  LearningDisclosure với màu theme, nhãn expanded và vùng chạm tối thiểu
  48px. Nội dung/mã nguồn tham chiếu vẫn giữ nguyên và chỉ mở theo yêu cầu.
- Google Sans và palette nâu–kem/navy sáng/tối giữ theo theme. Hero xuất hiện
  bằng opacity/translate 280ms một lần; giảm chuyển động tắt hiệu ứng và xoay
  chevron. Loading ban đầu dùng vùng nội dung căn giữa có sẵn của AppPage.

Learning tự sở hữu widget presentation, không còn nhập GoalContextCard từ
presentation của Assessment. Các adapter vẫn được ghép tại feature providers.

## Xác minh

253 regression Learning, luồng người học và App PASS; full analyzer PASS.
Bao gồm consent/cancel/reject, request pending/recovery, bằng chứng/mục tiêu
cũ, trạng thái AI chưa khả dụng, dữ liệu nguồn, SKIPPED, bản nháp/plan hết
hiệu lực, màn 320px/xoay ngang/chữ 2x và giảm chuyển động.

Đã xem preview synthetic ở cả sáng/tối cho mở đầu, thiếu điều kiện, bản nháp
và lộ trình đang học. Preview ở `output/research/learning-flow` và các capture
stage2 được Git ignore. Không dùng dữ liệu tài khoản hoặc gọi AI thật.
Native iOS và đo FPS thiết bị không thuộc kiểm tra UI này.

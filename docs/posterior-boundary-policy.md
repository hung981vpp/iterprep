# Posterior sát biên: đặc tả cho Assessment Service tiếp theo

**Trạng thái: đề xuất kỹ thuật, chưa hiện thực, chưa có ngưỡng chính thức.**
Không thêm API/service, enum production, tự đổi grid hoặc điều kiện công bố trong PR này.
Lõi toán học chỉ ước lượng phân phối trên grid đã cấu hình; kết quả hữu hạn/SD nhỏ không
chứng minh miền lưới đủ rộng hoặc năng lực đã có đủ bằng chứng.

## Bằng chứng giới hạn

Stress SYNTHETIC gồm 100 correct với b=3, prior Normal(0,1):

| Tích phân tham chiếu | EAP |
| --- | ---: |
| [-5,5] | 4.8931305749 |
| [-12,12] | 5.8475587641 |
| Chênh lệch do cắt miền | 0.9544281892 |

Giảm grid_step trên [-5,5] chỉ giảm discretization, không khôi phục khối xác suất đã
bị cắt. Tất cả SD/credible interval tính trong miền hẹp đều có thể quá tự tin. Phép
so sánh offline này không cho phép dùng EAP miền rộng thay kết quả của phiên hiện hành.

## 1. Chính sách phải được chốt trước khi mở phiên

Measurement config/snapshot tương lai cần chứa policy version, scale_key, grid/prior,
quadrature, định nghĩa edge band ở đơn vị logit hoặc số điểm, tiêu chí cảnh báo/dừng,
và quy tắc công bố. Những giá trị này phải có căn cứ thẩm định/kiểm thử độ nhạy; tài
liệu không gán con số mặc định hoặc ngưỡng đủ dùng production. Thiếu policy được chấp
nhận thì không mở phiên tuyên bố kết quả chính thức; có thể dùng nghiên cứu/exploratory
được gắn nhãn rõ, theo luồng được duyệt riêng. Không dùng JD hay difficulty label để đặt ngưỡng.

## 2. Chẩn đoán từng kỹ năng

Sau một update hợp lệ và trước selection/stop/publication, Service tương lai tính và
lưu diagnostics cùng đúng config fingerprint và answered_count của skill đó:

- **Edge probability mass hai phía:** tổng posterior weights trong [L,L+delta_L] và
  [U-delta_U,U], với delta thuộc policy đã chốt. Tính từ normalized log_weights bằng
  logsumexp để tránh mất đuôi; đây là khối xác suất *có điều kiện trong miền đã cắt*,
  không phải ước lượng lượng xác suất ngoài miền.
- **Vị trí mode và khoảng cách tới biên:** index của mode, distance của EAP/mode tới
  L/U (logit và grid cells). Phát hiện mode ở endpoint là dấu hiệu số học rõ nhưng
  không thay toàn bộ tiêu chí cảnh báo bằng điều kiện này.
- **Quantile/credible interval gần biên:** khoảng equal-tail theo mức do policy định
  nghĩa; lưu khoảng cách từ các quantile đến biên. Không coi credible interval trong
  miền cắt là bảo đảm coverage thực tế.
- **Lịch sử tín hiệu:** phía biên, diễn tiến mass/mode/count qua các update; chính sách
  duy trì hay xóa cờ cần có version và không được xóa vì SD đã nhỏ.

Chỉ tính diagnostics không tự sinh MET/BELOW. Mỗi skill được theo dõi độc lập; không
cộng bằng chứng từ prerequisite, luyện tập hoặc các skill khác để gỡ cờ. Nếu diagnostics
không tính được, coi việc đủ điều kiện công bố là chưa xác định, không mặc nhiên bỏ qua.

## 3. Khi nghi ngờ posterior sát biên

1. Giữ grid/prior/scale/engine của snapshot, không kéo dài grid, resample hoặc đổi prior
   giữa phiên một cách âm thầm. Không clip EAP vào một giá trị nhìn có vẻ an toàn.
2. Câu trả lời hợp lệ có thể được commit một lần cùng posterior/diagnostics theo transaction
   và idempotency của Service tương lai; cờ biên khác với lỗi đầu vào/số học. Nếu update
   thất bại thì rollback, không ghi posterior hoặc kết quả nửa chừng.
3. Chặn công bố kết luận năng lực của skill đang bị cờ hoặc chưa có đánh giá độ hội tụ
   theo policy. Dùng thông báo thiếu bằng chứng/độ tin cậy số học theo contract được duyệt
   sau này; nhãn trong tài liệu không phải enum production mới. Không gán MET/BELOW từ
   posterior truncated chỉ vì đủ count hoặc SD thấp. Kết quả toàn bài phải xét mọi skill
   bắt buộc và các điều kiện nghiệp vụ hiện hành, không âm thầm bỏ skill sát biên.
4. Nếu policy cho phép và ngân hàng có item hợp lệ cung cấp thông tin, tiếp tục trong
   giới hạn phiên đã chốt; không dùng câu chưa duyệt/chưa đủ điều kiện hoặc b giả để
   kéo posterior khỏi biên. Không tiếp tục vô hạn chỉ để tránh báo thiếu dữ liệu.
5. Khi hết item/giới hạn hoặc điều kiện policy dừng, trả lý do thiếu độ tin cậy/biên theo
   contract tương lai, kèm audit và cảnh báo giải thích được. Không công bố điểm chính
   thức thiếu bằng chứng. Việc giữ EAP nội bộ cho debug/research khác quyền hiển thị
   năng lực đã đo cho learner.

## 4. Mở rộng miền là một quy trình rõ ràng, không sửa state đang dùng

Phương án nghiên cứu/đánh giá lại: replay toàn bộ responses với exact item-version,
parameter-version/b, primary-skill, order, scale và prior đã lưu trên một config miền
rộng ứng viên. Tạo state/experiment mới với fingerprint mới, giữ nguyên state và audit
cũ. So sánh EAP/variance/SD, quantile, edge mass, discretization và convergence khi
tiếp tục mở miền/giảm step. Cần kiểm tra cả rare responses, prior lệch và chuỗi dài.
Không suy posterior mới chỉ từ posterior truncated: thông tin ngoài miền đã mất.

Nếu một quy trình migration/reanalysis được cho phép sau này, cần cấu hình/phê duyệt
rõ ràng, lineage từ phiên gốc, đối chiếu thang và replay có thể tái lập, hiển thị lý do
thay kết quả; không ghi đè kết quả đã công bố hoặc tự thay state trong phiên. PR hiện
tại không triển khai quy trình này.

## 5. Tiêu chí kiểm thử dự kiến trước khi hiện thực Service

- Stress trên và đối xứng toàn sai/biên dưới phải được chẩn đoán theo policy thử nghiệm
  có nhãn SYNTHETIC; case interior không được cảnh báo vô cớ theo cùng policy.
- NaN/config mismatch/diagnostic failure không làm publication fail-open.
- Replay request không tăng count/cảnh báo lần hai; state, answer và diagnostics commit
  nguyên tử. Nhận câu trả lời hợp lệ không tự động đồng nghĩa đủ điều kiện công bố.
- Không đổi fingerprint/grid/prior/scale giữa các item; thử đổi bị từ chối hoặc tạo
  quy trình replay riêng có lineage. Skill A sát biên không đổi posterior skill B.
- Hết ngân hàng/giới hạn trả lý do thiếu dữ liệu; không fake b/approval hay tự đặt ngưỡng.
- Kiểm tra authorization/audit và hồi phục phiên vẫn giữ cờ/diagnostics.

Các test trên là **yêu cầu cho giai đoạn tiếp theo**, chưa phải test Service đã chạy.
Trước khi hiện thực, cần người có trách nhiệm phương pháp đo chốt policy và kiểm chứng
ngưỡng trên dữ liệu/phạm vi hợp lệ. Tài liệu chuẩn bị quyết định đó, không tự chọn thay.

# Nghiên cứu

- `simulation/`: mô phỏng với seed và năng lực chuẩn.
- `experiments/`: cấu hình, đầu vào và manifest cho từng lần chạy.
- `results/`: đầu ra được truy vết theo cấu hình/phiên bản.

Hiện chưa có thuật toán hoặc kết quả thực nghiệm. Dùng lõi đánh giá từ backend ở bước
hiện thực sau; không sao chép thuật toán sang client. Không trộn dữ liệu mô phỏng vào
hồ sơ người học thật. Chỉ báo RMSE/MAE hoặc Precision/Recall/F1 khi có đối chứng phù hợp.

## Question Bank Research v0.3

- `mappings/competency-v0.3.json`: ánh xạ 21 kỹ năng nghiên cứu sang taxonomy vận hành,
  giữ hash/version và đánh dấu tương đương một phần; không seed kỹ năng/framework.
- `tools/analyze_jd_v03.py`: thống kê mô tả offline, một JD/kỹ năng chỉ đóng góp tối đa
  một lần; giữ cả kỹ năng không có bằng chứng. Tần suất không phải ngưỡng theta.
- [Bảng ánh xạ](../docs/research-skill-mapping.md), [API/importer](../docs/question-bank-api.md),
  [thiết kế pilot](../docs/pilot-study-design.md), [trạng thái](../docs/implementation-status.md).

Ngân hàng thật, đáp án, báo cáo theo item và đầu vào nghiên cứu nằm ngoài Git trong
`output/research/` hoặc thư mục private do người vận hành cung cấp. Gói v0.3 giữ nguyên
48 câu corrected v0.2.1, thêm 24 câu/24 họ mới; 72 câu vẫn chưa được chuyên gia duyệt.
Không coi QA kỹ thuật, dữ liệu mô phỏng hoặc fixture test là kết quả pilot.

### Ngân hàng ứng viên chính hiện tại: Muse v0.3.2

`question-bank-selection.json` lưu package/hash được người vận hành chọn, không chứa
đáp án. Gói Codex v0.3 ở trên chỉ còn là lịch sử. Muse v0.3.2 có 72 câu, 59 item có
content_version/revision_history và 13 item thiếu; importer không suy diễn phần thiếu.
Xem [kết quả tiếp nhận và PostgreSQL local](../docs/question-bank-muse-v032.md).

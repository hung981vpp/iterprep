# Psychometric Engine: Rasch 1PL và Grid EAP

Trạng thái: lõi số học phát triển `1.0.0-dev`, độc lập HTTP/DB/Auth/Flutter/AI.
Không phải hệ thống assessment chính thức hoặc mô hình đã được thẩm định.

## Căn cứ và khác biệt tài liệu

Đã đọc BA v3.2 (26 trang), SRS v1.0 (40 trang), System Design v1.0 (65 trang,
đặc biệt mục 10.1–10.2/trang 46) và Competency Framework v0.1 (11 trang).
Thiết kế yêu cầu Rasch/EAP theo kỹ năng, log posterior, prior chưa là kết quả đo và
kiểm tra độ nhạy. Grid [-5,5]/0.05, N(0,1) là cấu hình kỹ thuật khởi đầu.

System Design đặt một số hàm Rasch/EAP ở diagnosis/ và nhắc Supabase Storage/29 bảng;
mã nguồn hiện hành sở hữu assessment/ và đã chọn R2, schema có các migration mới hơn.
Theo yêu cầu giai đoạn này, engine nằm trong assessment/, không đổi storage/schema,
không tạo diagnosis/GACAT hoặc tự áp dụng thiết kế cũ thay kiến trúc hiện hành.

## Mô hình và phép tính

`P(theta,b) = sigmoid(theta-b)`, hệ số phân biệt cố định 1, không có guessing.
`I(theta,b) = P(1-P)`, cực đại 0.25 khi theta=b. Dùng scipy.special.expit; thông tin
tính bằng expit(d)*expit(-d) để tránh mất phần bù khi P đã làm tròn thành 1.
Không clipping xác suất hoặc b để thay đổi mô hình. Đây là mô hình đơn chiều theo
từng kỹ năng, giả định local independence và các item cùng thang đã biết.

Lưới đều gồm hai biên, số điểm `(max-min)/step + 1`; span phải chia hết step trong
dung sai đếm điểm 1e-8. Mặc định có 201 điểm. Prior là Normal(mean,sd) được giới hạn
trên miền lưới rồi chuẩn hóa. Trọng số ban đầu tỷ lệ phi(theta_j)*delta với hệ số
0.5 tại hai biên cho trapezoid; delta và hằng số mật độ chung triệt tiêu khi chuẩn hóa.
Có thể cấu hình rectangle, giữ nhất quán cho cả prior và posterior.

Cập nhật với u thuộc {0,1}: `l'_j = l_j + u log P_j + (1-u) log(1-P_j)`.
Thực thi log-likelihood bằng logaddexp; trước khi cộng prior, bỏ hằng số không phụ
thuộc theta bằng đồng nhất thức đại số. Vì vậy đáp án đúng rất hiếm ở b=1e300 vẫn
giữ độ nghiêng exp(theta), không mất chênh lệch do trừ hai số log rất lớn.
Chuẩn hóa: `z=l'-max(l')`, `log_w=z-logsumexp(z)`. Không nhân chuỗi xác suất thô.
Prior cũng dùng hiệu hai bình phương quanh anchor để giảm mất độ chính xác.

Với các trọng số đã chuẩn hóa: EAP=sum(w*theta), variance=sum(w*(theta-EAP)^2),
SD=sqrt(variance); Expected Fisher Information là trung bình I(theta,b) theo posterior.
Các hàm trả variance/SD và thông tin để lớp chọn câu sử dụng, không tự đặt ngưỡng đạt.

## Module và public interface

Tất cả nằm ở `backend/app/assessment/psychometrics.py`, không import FastAPI,
PostgreSQL, Supabase, Flutter hoặc AI. Có test import trong interpreter riêng.

| Interface | Vai trò |
| --- | --- |
| rasch_probability(theta,b) | Scalar/NumPy broadcast, xác suất [0,1] |
| item_information(theta,b) | Scalar/vector thông tin [0,0.25] |
| EAPConfig | Grid/prior/quadrature/scale, immutable, cấu hình được |
| build_grid(config) | NumPy float64 grid mới, kiểm tra độ phân giải |
| initialize(config) | Prior normalized, answered_count=0 |
| update(state,b,response) | State mới, không sửa state đầu vào |
| distribution_moments(state) | Mean/variance/SD số học, gồm prior để chọn câu |
| estimate(state) | UNMEASURED với các giá trị None khi count=0; OBSERVED sau trả lời |
| expected_information(state,b) | Tích phân thông tin theo prior/posterior, scalar hoặc vector b |
| PosteriorState.to_dict/to_json | Serialization có schema/engine/config fingerprint |
| PosteriorState.from_dict/from_json | Validate và restore vào object mới, expected_config tùy caller |
| MultiSkillState | Khởi tạo, update_skill, for_skill, dict/JSON round-trip theo từng kỹ năng |

```python
from app.assessment.psychometrics import (
    EAPConfig, MultiSkillState, PosteriorState, estimate, expected_information,
)

config = EAPConfig()  # Development defaults, not validated measurement policy.
states = MultiSkillState.initialize(["synthetic-python", "synthetic-sql"], config)
updated = states.update_skill("synthetic-python", b=0.4, response=True)
assert states.for_skill("synthetic-python").answered_count == 0
assert estimate(updated.for_skill("synthetic-sql")).eap is None
result = estimate(updated.for_skill("synthetic-python"))
information = expected_information(updated.for_skill("synthetic-python"), [-1, 0, 1])
restored = PosteriorState.from_json(
    updated.for_skill("synthetic-python").to_json(), expected_config=config,
)
```

## State, validation và ổn định số

State là frozen dataclass; log_weights là tuple, config chỉ có giá trị immutable.
Multi-skill state lưu các cặp skill/state bất biến, sắp theo skill ID; thay một kỹ năng
không thay các kỹ năng khác. Hai learner container không dùng chung mutable array.
Không suy năng lực từ nhãn phụ hoặc cạnh prerequisite.

Wire schema 1 ghi engine_version, toàn bộ config, SHA-256 fingerprint config,
log_weights và answered_count. Kiểm tra số điểm, vector 1D, finite, chuẩn hóa
|logsumexp|<=1e-10, count integer không âm (không bool), schema và engine tương thích.
Count=0 phải khớp prior; count>0 mới xuất EAP như quan sát. Khôi phục vào một cấu hình
khác (grid/prior/quadrature/scale) bị từ chối khi truyền expected_config. Không có
resampling ngầm; migration trạng thái khác cấu hình chưa được hiện thực. Fingerprint
ràng buộc cấu hình, không phải chữ ký xác thực hoặc chứng minh count là hợp lệ.

Từ chối NaN/infinity, bool/string/complex trong tham số số học, response ngoài bool hoặc
integer 0/1, step/grid/prior không hợp lệ, state sai cấu trúc. Float64 phải biểu diễn
được theta-b và các phép tính prior/moment; trường hợp vượt miền số học báo lỗi thay
vì overflow âm thầm. Tối đa 1,000,001 điểm là giới hạn tài nguyên, không phải ngưỡng
năng lực. Vector xác suất có thể làm tròn thành 0/1, exp(log_weights) có thể underflow
ở đuôi rất nhỏ; log weights vẫn lưu finite và likelihood không lấy log của xác suất
đã làm tròn. Không tuyên bố độ chính xác tùy ý trên mọi float64/config.

## Golden test độc lập

Fixture an toàn: `backend/tests/fixtures/rasch_eap_golden.json`, toàn bộ SYNTHETIC.
Expected values được sinh bằng scalar math log-likelihood và scipy.integrate.quad
adaptive, epsabs/epsrel 1e-12, không gọi engine hoặc dùng grid của engine. Hàm tham
chiếu ở `research/simulation/quadrature_reference.py` chỉ dùng kiểm chứng. Test tính
lại reference (abs 2e-11) rồi so sánh engine (abs 5e-6, rtol=0).
Input chi tiết nằm trong fixture: prior, một đáp án đúng/sai b=0, chuỗi mixed năm câu,
20 đáp án đúng/sai b=0, rare-correct b=1000 và prior mean=0.6/sd=1.4.

| Case | EAP reference | EAP engine | Sai số EAP | Sai số lớn nhất của mean/var/SD/EFI |
| --- | ---: | ---: | ---: | ---: |
| prior | 0.000000000000 | -0.000000000000 | 5.55e-17 | 6.81e-08 |
| one_correct | 0.413239225126 | 0.413239211790 | 1.33e-08 | 5.71e-08 |
| one_wrong | -0.413239225126 | -0.413239211790 | 1.33e-08 | 5.71e-08 |
| mixed | 0.177449096676 | 0.177449096651 | 2.57e-11 | 1.23e-10 |
| twenty_correct | 2.214433734057 | 2.214433208968 | 5.25e-07 | 1.27e-06 |
| twenty_wrong | -2.214433734057 | -2.214433208968 | 5.25e-07 | 1.27e-06 |
| rare_correct | 0.999866171611 | 0.999865753597 | 4.18e-07 | 1.45e-06 |
| shifted_prior | 0.951385000693 | 0.951384266468 | 7.34e-07 | 2.53e-06 |

Sai số lớn nhất tám case là khoảng 2.5251e-6; không phải bảo đảm chung cho mọi posterior.
Test còn có P=0.5, I=0.25, đơn điệu, cực trị, chuỗi 3,000 toàn đúng/toàn sai,
đổi thứ tự 100 đáp án, state round-trip/config mismatch, bất biến khi lỗi và đa kỹ năng.

## Phân tích độ nhạy: cắt miền và discretization tách riêng

Script `research/simulation/grid_sensitivity.py` chạy chín case (tám golden + stress
100 đáp án đúng b=3), năm cấu hình, tổng 45 so sánh. Từng grid được đối chiếu với
quad trên cùng miền; tác động cắt miền đối chiếu quad cùng miền với quad [-12,12].
Thời gian là median của chín case median, mỗi case năm lần, trên máy local đang chạy
các tác vụ khác; không phải benchmark production hoặc thời gian xác định.

| Miền | Step | Điểm | Max EAP discretization, 8 case | EAP discretization stress | EAP truncation-only stress | Median case ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [-5, 5] | 0.1 | 101 | 2.93e-06 | 0.0112663 | 0.954428 | 0.952 |
| [-5, 5] | 0.05 | 201 | 7.34e-07 | 0.002941 | 0.954428 | 1.315 |
| [-5, 5] | 0.025 | 401 | 1.84e-07 | 0.000743378 | 0.954428 | 1.484 |
| [-8, 8] | 0.05 | 321 | 1.27e-11 | 1.47879e-07 | 1.45668e-05 | 1.508 |
| [-8, 8] | 0.025 | 641 | 3.17e-12 | 3.70175e-08 | 1.45668e-05 | 1.963 |

Stress có EAP quad [-5,5] khoảng 4.89313 và quad [-12,12] khoảng 5.84756.
Giảm step không khôi phục đuôi bị cắt. Grid mặc định có sai số discretization stress
khoảng 0.00294, vượt dung sai của tám golden; test ghi nhận giới hạn này, không bỏ
case hoặc nới assertion để che lỗi. Không chọn grid/prior tối ưu từ chín ví dụ.
Assessment Service sau này cần chính sách kiểm tra biên và độ hội tụ đã thẩm định.

## Mô phỏng tái lập

`research/simulation/rasch_simulation.py` chỉ sinh item số học mới, không đọc 72 câu
Muse, không quy đổi EASY/MEDIUM/HARD sang b. Gọi trực tiếp engine backend để sinh P
và ước lượng EAP, không sao chép engine vào research.

```powershell
backend/.venv/Scripts/python.exe research/simulation/rasch_simulation.py --seed 247 --learners 500 --skills 2 --items 24 --output output/research/my-simulation
backend/.venv/Scripts/python.exe research/simulation/grid_sensitivity.py --output output/research/my-grid-check
```

Cho phép seed, số learner/kỹ năng/câu mỗi kỹ năng, grid, prior, quadrature; theta và b
có phân phối normal hoặc uniform. Normal dùng location/SD, uniform dùng location±scale.
SeedSequence sinh ba stream PCG64 độc lập cho theta, b và response uniforms.
Chạy fixed-order, không triển khai adaptive selection hoặc so sánh CAT/GACAT.

Kết quả đã chạy hai lần seed 247, 500 learner mô phỏng, hai kỹ năng, 24 item/kỹ năng
(24,000 response, 1,000 ước lượng), theta~Normal(mean=0, SD=1), b~Normal(mean=0, SD=1.2), grid/prior mặc định:
RMSE=0.4684358282, MAE=0.3683182389, Bias=-0.0236196060.
Thời gian 27.7939s và 26.7169s; deterministic-results.json bằng byte, SHA-256
`118a775a2d8bd7507721608a0ecf329a5f8704815f40e591772499513aac8762`.
Run ghi commit `b55ec920eb7eede1d9a0d997e911c140d8f334c2`, engine/source hashes
và tracked_tree_dirty=false. Commit sau đó chỉ bổ sung kiểm chứng/tài liệu; hash engine
và simulation runner trong manifest được đối chiếu lại khi bàn giao.

Mỗi run có manifest.json (config/seed, engine/library versions, SHA, source hash),
deterministic-results.json (theta thật giả lập, EAP, SD, count, b/response và metrics)
và runtime.json (wall time/platform không deterministic). Không ghi đè thư mục run
đã có dữ liệu. Output ở output/research/ ignored, không đẩy raw output lên GitHub.
Dữ liệu xác định tái lập trong môi trường/library/RNG đã ghi; không bảo đảm byte
giống nhau qua mọi phiên bản thư viện hoặc kiến trúc CPU.

## Tích hợp tiếp theo và giới hạn nghiệp vụ

Engine nhận b số học, không chứng minh nguồn/thang/điều kiện sử dụng. Lớp Assessment
Service phải kiểm tra user/owner, item được duyệt, eligibility, parameter_kind
PROVISIONAL/CALIBRATED, scale và policy; thực hiện idempotency/receipt/transaction
trước khi gọi một lần và ghi state nguyên tử. Hàm update không chống gửi trùng: gọi
hai lần là hai update. SYNTHETIC chỉ thuộc nghiên cứu/test, không thêm enum production.

Muse v0.3.2 vẫn UNREVIEWED/IRT null, không được dùng làm nguồn b, không có calibration
hoặc expert approval giả. Không dùng practice để cập nhật kết quả assessment chính thức,
không suy target_theta từ JD, không gán MET/BELOW, không công bố framework từ mô phỏng.
Không API assessment/pilot, mobile assessment UI, Bayes/GACAT, Agent/RAG/Learning hoặc
reassessment trong giai đoạn này; không migration engine, Cloud apply hoặc triển khai VPS.

Nguồn công cụ số học: [expit](https://docs.scipy.org/doc/scipy/reference/generated/scipy.special.expit.html),
[logsumexp](https://docs.scipy.org/doc/scipy/reference/generated/scipy.special.logsumexp.html),
[quad](https://docs.scipy.org/doc/scipy/reference/generated/scipy.integrate.quad.html).

## Đính chính final review: file bytes và boundary policy

[Final review](phase4-final-review.md) đính chính hash của run Windows đầu: manifest
cũ tính hash buffer LF trong khi file có CRLF. Không sửa lại lịch sử output. Writer
hiện dùng UTF-8/LF bytes, hash từ file đã ghi; hai run mới seed 247 khớp hash và parsed
JSON cũ, max delta EAP/SD=0. Kernel số học không đổi.

[Đặc tả posterior sát biên](posterior-boundary-policy.md) chuẩn bị diagnostics và
gating tại Service tương lai; chưa có ngưỡng chính thức, resampling giữa phiên hay
Assessment Service implementation.

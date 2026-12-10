# Phase 4 final review: hash file và replay contract

Trạng thái: hai lỗi đã sửa, kiểm thử local hoàn tất, chờ review PR #2; chưa merge.
Không thay đổi Rasch/EAP kernel, không hiện thực Assessment Service, không migration/Cloud apply.

## 1. Deterministic output là byte UTF-8/LF

`research/simulation/rasch_simulation.py` ghi deterministic-results.json bằng
write_bytes(data.encode("utf-8")), rồi SHA-256 chính result_path.read_bytes().
Manifest ghi rõ UTF-8/LF. Không còn dựa vào text-mode newline hoặc hash buffer chưa
được đọc lại. Commit sửa: `0e9a521`.

Regression đối chiếu manifest/return value với byte thật trên đĩa, newline LF, canonical
JSON UTF-8 và hai run bằng byte. Test khác mô phỏng Windows text-mode CRLF ngay trên
Linux CI để lỗi cũ không lọt chỉ vì runner dùng Unix. Expected hash lấy từ file, không
lấy từ chính giá trị return của implementation làm nguồn đúng duy nhất.

### Bằng chứng lịch sử và hai run mới

Bằng chứng cũ được giữ nguyên tại output/research/phase4-simulation-a, -b và gói
IterPrep_Phase4_Validation.zip. Đã rehash 30 file lịch sử trước/sau, không thay đổi.

| Dữ liệu | SHA-256 deterministic-results.json |
| --- | --- |
| File cũ thực tế trên Windows (CRLF) | `19b995fe5606bdb0c04a5ba41a8c3683451f0538c8522c64a54e2df19c082d86` |
| Hash buffer mà manifest cũ ghi (LF, không khớp file cũ) | `118a775a2d8bd7507721608a0ecf329a5f8704815f40e591772499513aac8762` |
| Hai file mới UTF-8/LF, khớp chính manifest từng run | `118a775a2d8bd7507721608a0ecf329a5f8704815f40e591772499513aac8762` |

Không sửa manifest cũ để che lỗi. Thông tin SHA trong báo cáo Phase 4 đầu tiên là hash
buffer LF được ghi trong manifest, chưa phải hash byte file Windows; bảng trên đính
chính rõ. Hai run mới chỉ thay newline byte, parsed JSON bằng sâu dữ liệu cũ.

Chạy lại seed 247 / 500 learner tổng hợp / 2 skill / 24 item mỗi skill, 24,000 response
và 1,000 estimate, bằng đúng cấu hình lần trước; commit thực thi
`bff138a99dcc4f2eefec22e3f019b96268775ce1`, tracked_tree_dirty=false.
Hai thư mục mới: output/research/phase4-final-review-sim-a và -b. Hash engine kernel
giữ nguyên `fd99d880f393f759716341b72dcc2847669efb85100ca1e9961af156c7cc399f`.

Max absolute delta so với dữ liệu cũ: EAP=0, posterior SD=0, theta thật giả lập=0;
responses, difficulties, count và mọi trường parsed JSON khớp tuyệt đối (tolerance
kiểm tra số đặt 1e-12). RMSE=0.4684358281716487, MAE=0.36831823886112774,
Bias=-0.02361960603370435 không đổi. Hai runtime mới 7.2695s / 7.3594s, phụ thuộc
môi trường/tải máy, không phải bằng chứng tối ưu hiệu năng so với lần chạy trước.
Tất cả run gắn SYNTHETIC/SIMULATION, không người tham gia hay hiệu chuẩn thực tế.

## 2. Replay phải giữ ngữ nghĩa vận hành

Commit sửa: `bff138a`. Khóa batch vẫn package_name + package_version và artifact hash.
Trước khi đọc receipt để trả replay, importer so sánh import contract canonical với
contract được ghi trong batch.provenance (JSONB append-only đang có):

- contract_version và projection_decoder; schema_version/source_format.
- projection.technologies (kể cả thứ tự, do projection lưu dưới dạng list).
- data_class, data_scope=RESEARCH, level projection=FRESHER.
- research-skill -> operational-skill mapping chỉ cho các skill được nhập.
- provenance và lineage: attribution của nguồn, được bảo vệ nguyên cấu trúc; không
  coi các ghi chú nằm trong provenance là annotation tự do để thay nguồn.

Khác contract trả ContentError code **import_operational_conflict**, status **409**,
cả preview và apply, trước khi tạo batch/item/question/audit mới. Artifact hash đổi
vẫn trả import_version_hash_conflict như trước. Caller không thể cung cấp import_contract
giả để ghi đè contract do server tính. Không thêm bảng, cột, role hoặc migration.

### Metadata mô tả và tương đương legacy/modern

Title, description, notes, nhãn bank_role và extension không được decoder dùng là
metadata mô tả: thay đổi không được coi là request thay projection và không ghi đè
provenance gốc của batch. File location và wrapper legacy/modern không ảnh hưởng
question được tạo. Nếu mở rộng decoder để dùng metadata mới cho nghiệp vụ, phải
thêm nó vào contract và tăng version phù hợp trước khi sử dụng.

Coverage/item_count/family_count là điều kiện validation đầu vào được kiểm chứng
mỗi lần load_bundle, không biến đổi question rows. Có thể thay coverage và vẫn replay
nếu file thực tế thỏa policy mới, còn sai policy/count thì không qua validation.
Legacy version và modern package_version/schema_version normalize về cùng ngữ nghĩa;
projection thiếu mặc định Python tương đương projection Python explicit. Không so
sánh toàn bộ wrapper JSON để tạo conflict giả giữa hai dạng này.

Batch cũ chưa có contract: dùng manifest đã lưu và defaults của format legacy; mapping
đọc từ receipt/source skill và question/skill đã lưu, không lấy mapping request làm
lịch sử cũ. Không rõ, thiếu hoặc mapping không duy nhất thì conflict để review, không
tự backfill contract hoặc sửa provenance. Nếu question legacy đã được biên tập đổi
skill, replay có thể conflict an toàn và cần review riêng.

Regression gồm 11 integration case: đổi projection/provenance/lineage ở preview/apply
đều 409, không đổi receipt/version/audit; legacy/modern + metadata mô tả replay không
ghi đè nguồn; batch trước contract vẫn replay default và chặn đổi projection; mapping
thay đổi với cả batch cũ/mới bị chặn; caller không bypass bằng contract giả.
Ngân hàng Muse v0.3.2 không được chỉnh sửa. Fixture test chỉ là dữ liệu tổng hợp an toàn.

## 3. Chuẩn bị chính sách biên: chỉ đặc tả

[posterior-boundary-policy.md](posterior-boundary-policy.md) mô tả edge mass hai phía,
mode, quantile/credible interval và lịch sử diagnostics theo từng skill; policy/version
cần chốt trước phiên. Stress 100 correct b=3 có EAP 4.89313 trên [-5,5] so với 5.84756
trên [-12,12], truncation-only ~0.95443 logit. Không tự đặt ngưỡng chính thức.

Service tương lai phải giữ snapshot grid/prior/fingerprint, chặn publication thiếu
bằng chứng, commit response/state/diagnostics nguyên tử và đảm bảo idempotency.
Nếu cần miền rộng hơn, replay responses/parameter snapshot vào analysis mới có lineage;
không resample/sửa grid giữa phiên hoặc ghi đè kết quả. Tài liệu liệt kê test cần có
trước triển khai; chưa có Assessment Service code/API hoặc enum production mới.

## 4. Kết quả và phạm vi kiểm chứng

- Full backend: **265 PASS, 0 FAIL, 0 SKIP**, từ baseline 253 của PR #2 trước review.
- Regression research/golden: 19 case; integration replay contract: 11 case (đã nằm
  trong full suite), giữ assertion số học và kiểm tra không mutation khi conflict.
- Database/RLS: **45 PASS** trên PostgreSQL/PGlite local + pgvector.
- Ruff check và Ruff format check sạch; còn một cảnh báo Starlette/httpx deprecation.
- Client không đổi trong lần sửa này; không chạy lại hoặc báo test client cũ là mới.
- Báo cáo kiểm chứng byte/run và checksum lịch sử nằm ở output/research/phase4-final-review/.

Chưa merge PR #1/#2, không apply migration/import Cloud, không publish framework,
không bank/answer keys/ZIP riêng tư trên GitHub. File .vscode/settings.json của người
dùng giữ nguyên untracked. Bàn giao SHA HEAD và CI cuối trực tiếp cùng PR #2; dừng để
review lần cuối, chưa bắt đầu Assessment Service.

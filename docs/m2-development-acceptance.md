# M2 — Nghiệm thu Assessment và hồ sơ năng lực

## Kết quả trên Pixel

Ngày 17/12/2026, app Android đã dùng tài khoản Google thử từ M1 để đọc lại
mục tiêu Backend Developer / Intern / Python (DEV ONLY), mở readiness, bắt đầu
INITIAL, trả lời và hoàn thành một phiên GACAT gồm sáu câu trên sáu family.
Sau câu thứ hai, app được force-stop rồi mở lại. Màn Assessment khôi phục đúng
phiên và câu thứ ba. Từ màn hoàn thành, nút xem hồ sơ mở đúng mục tiêu nghề nghiệp.

Dữ liệu có nhãn **SYNTHETIC / DEV ONLY**. Mỗi stem ghi rõ phiên thử phần mềm,
chưa hiệu chuẩn năng lực. Cấu hình dùng TEST, EXPLORATORY, tham số PROVISIONAL
và trọng số nghiên cứu synthetic hiện có. GACAT/Rasch/EAP và publication guards
được tái sử dụng nguyên trạng.

| Kiểm tra thực tế | Kết quả |
| --- | --- |
| API readiness, start, answer và restore từ Pixel | HTTP 200/201 |
| Số câu trả lời và family đã expose | 6 / 6 |
| Chiến lược trong cả sáu issuance trace server | GACAT_V1 |
| Khôi phục giữa phiên | Đúng phiên, đã trả lời 2 câu, tiếp câu 3 |
| Trạng thái cuối | COMPLETED |
| Result availability | false |
| Skill result | INSUFFICIENT, evidence_count 6, theta và SD công bố null |
| Hồ sơ trên Pixel | Thông báo chưa đủ bằng chứng công bố hồ sơ |
| Replay receipt câu đầu qua service và restricted DB | Giữ nguyên ACK cũ, count và số receipt không tăng |
| Database runtime Assessment | tn_assessment_api → tn_assessment, TLS verify-full |
| Learner DTO | Không có key, explanation, posterior hoặc selection trace |
| Goal M1 | Giữ đúng một goal hiện hành |
| Bốn evidence nghiệm thu M1 được pin trước M2 | SHA-256 4/4 khớp |

Kết quả này xác nhận luồng nghiệp vụ trong môi trường phát triển. Năng lực đo
chính thức cần ngân hàng đã duyệt/hiệu chuẩn và measurement policy đủ điều kiện.
Cấu hình TEST tiếp tục bị runtime production từ chối.

## Cấu hình được bổ sung

`scripts/dev/m2_runtime.py` mở rộng môi trường M1 đang có bằng một login
Assessment riêng trên đúng PostgreSQL loopback 127.0.0.1 port 55441,
database iterprep_m1 và CA phát triển đã pin. Các trường settings được allowlist,
không kế thừa environment/.env của terminal. Startup dùng app.factory để tránh
khởi tạo app mặc định trước khi cấu hình cô lập được áp dụng.

Chỉ launcher phát triển có kiểm tra đích local mới dùng DI hiện có
`allow_test_configs=True`. Endpoint và launcher production giữ nguyên. AI/RAG
chưa được bật trong môi trường này.

Setup tạo 12 câu/family tổng hợp, source tham chiếu fixture example.invalid,
review và parameter có provenance SYNTHETIC. Enum OPERATIONAL và luồng Expert
Review được dùng theo fixture kiểm thử hiện có trong DB cô lập. Đây là dữ liệu
phần mềm tổng hợp, không phải nội dung/chứng nhận chuyên gia hay calibration thật.
Mục tiêu và hồ sơ M1 được giữ nguyên. Setup từ chối chạy lại khi đã có cấu hình M2
hoặc assessment configuration khác, tránh ghi đè dữ liệu nghiệm thu.

Không cần sửa engine, API nghiệp vụ, giao diện, dependency hoặc migration.

## Khởi động lại môi trường đã chuẩn bị

Dùng backend venv/lock hiện có và đúng checkout giữ runtime M1. Config private
nằm trong tmp được Git ignore. Chứng chỉ phát triển M1 có thời hạn bảy ngày.

```powershell
# Chỉ một lần trên môi trường M1 đã được nghiệm thu và có tài khoản thử
python scripts/dev/m2_runtime.py setup
# Các lần sau giữ nguyên volume, config và dữ liệu
docker start iterprep-m1-pg
python scripts/dev/m2_runtime.py serve
# Pixel chạy app M1 đã cài với API_BASE_URL=http://localhost:8017/v1
E:/DATN/android-sdk/platform-tools/adb.exe reverse tcp:8017 tcp:8017
```

Dừng backend M1 đang chiếm port 8017 trước khi chạy launcher M2. Không chạy lại
init M1. Ngân hàng 12 family cho phép tối đa hai phiên sáu câu theo UNSEEN_EVER.
Khi pool thiếu, readiness phải báo thiếu câu độc lập. Thêm dữ liệu thử là thao tác
fixture chủ động, không reset exposure để che lỗi.

## Regression và evidence

- Unit launcher M1/M2, gồm startup process mới với environment/.env ngoài phạm vi và guard TEST production — **22 PASS**, gồm **9 test M2 mới**.
- Assessment Service integration hiện có — **7 PASS**.
- Flutter Assessment/Competency widget và API contract — **90 PASS**.
- Flutter analyze và Ruff backend/dev scripts — **PASS**.
- Main sau merge PR #35 — Checks [50075571963](https://github.com/hung981vpp/iterprep/actions/runs/50075571963) **PASS** tại merge commit `ad4430ec6ce922ec5cf8970c25899b3b05c17817`.

CI đầy đủ của M2 được đối chiếu theo exact HEAD của PR bàn giao. Kết quả native
PostgreSQL/concurrency đầy đủ lấy từ CI, tách với các phép kiểm tra local kể trên.

Bằng chứng local được giữ trong `tmp/m2-development`, gồm acceptance.json,
requests.jsonl, JUnit Assessment regression, log Flutter và ảnh Pixel readiness,
câu hỏi, restore giữa phiên, hoàn thành, hồ sơ. `tmp/m1-development` vẫn nguyên.
Manifest/ZIP nghiệm thu chỉ chứa báo cáo đã lọc và ảnh fixture. Runtime private,
chứng chỉ private, subject Auth và DSN không thuộc gói chia sẻ hoặc Git.

## Giới hạn còn lại

M2 hoàn tất luồng với trạng thái thiếu bằng chứng đúng dữ liệu. Chưa có phép đo
năng lực chính thức hoặc live AI trong mốc này. Cloud database, dữ liệu Muse,
VPS/R2/CD và worktree thiết kế của Gemini giữ nguyên. PR M2 dừng ở review.

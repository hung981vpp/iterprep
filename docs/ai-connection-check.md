# Kiểm tra kết nối AI

Owner chỉ cần lưu kết nối và kiểm tra kết nối. Form có Lưu kết nối và Kiểm tra
kết nối; drawer có Kiểm tra kết nối dùng khóa đã lưu, không cần nhập lại khóa.
Kết quả hiện bằng Kite toast. Không có xác nhận lần hai, nhập ID kỹ thuật, poll
hay điều phối tác vụ chạy nền.

- Form tái sử dụng `POST /admin/ai/models/discover` với khóa vừa nhập trong bộ nhớ.
- Drawer gọi `POST /admin/ai/provider-versions/{id}/check-connection`, body rỗng.
  FastAPI dùng admin đã xác minh và môi trường máy chủ. Helper private chỉ trả
  context đã mã hóa cho role Operations và kiểm tra Admin/ACTIVE account,
  đúng environment/provider-key/purpose và lifecycle credential/provider.
- Backend xác minh chữ ký, trạng thái và thời hạn của policy đã pin lẫn policy
  hiện tại; lấy giao của địa chỉ/profile cho phép, giới hạn chặt nhất và hợp các
  dải mạng bị cấm. Giữ DNS pinning, TLS, không redirect/retry và semaphore có sẵn.
- Chỉ gửi GET `/models` kèm khóa server-side. Sau khi có kết quả, kiểm tra lại
  quyền Admin, lifecycle khóa/provider và policy. Model đã chọn phải có trong
  danh sách. Không giữ transaction/kết nối DB khi gọi mạng.
- Response chỉ có provider_id, CONNECTED, model, model_count, checked_at. Không
  trả plaintext, ciphertext, envelope, header, nội dung lỗi provider hay DSN.
  Cache-Control là no-store. Client bỏ kết quả cũ khi đổi phiên/đóng drawer.
- Không tạo probe, permit, proof hoặc operation config, không gọi suy luận,
  không đặt VERIFIED/ACTIVE và không coi kết quả này là enabled_for_app.

`/models` trả lời và liệt kê model chỉ xác nhận khả năng truy cập danh mục ở lần
kiểm tra đó. Một dịch vụ có thể công khai danh mục mà không kiểm tra API key;
kết quả không chứng minh quyền suy luận, danh tính mô hình hay chất lượng AI.
Nhà cung cấp không hỗ trợ `/models` trả lỗi rõ ràng; vẫn cho lưu kết nối.

Migration bổ sung `20261228052736_ai_saved_connection_check.sql` chỉ thêm helper
hẹp, không thay dữ liệu, role membership, ngân hàng câu hỏi hay kết quả đánh giá.
Migration `20261228054750_ai_connection_check_claim_context.sql` đọc user claim
đã xác thực do ModuleDatabase đặt, tương thích owner không có USAGE schema Auth
trên Cloud. Giữ nguyên kiểm tra Admin/ACTIVE account và ACL, không cấp quyền Auth.
Luồng setup/activation cũ giữ tương thích và mặc định tắt. Bước kiểm tra kết nối
không sử dụng hoặc mở rộng trust SECURITY sang BUDGET.

## Xác minh local với API thật — 2026-12-28

Hai migration helper đã áp lên Cloud bằng giao dịch khôi phục chính xác quyền
owner tạm thời trước commit. Owner vẫn không có USAGE schema Auth; client không
có EXECUTE helper hoặc quyền đọc context/khóa. Không có thay đổi trust ký budget.

Một GET `/models` thật qua cùng service/transport với khóa đã lưu trả CONNECTED:
model đã chọn có trong 484 model được trả về. Đây là kiểm tra tầng service với
login Operations và Admin hiện có; không phải browser/OAuth E2E hay suy luận.
Biên bản chỉ chứa metadata an toàn, giữ trong private và không commit dữ liệu
kết nối/credential thực. Số lượng dữ liệu được bảo vệ khớp trước/sau; bảng setup
job, budget, inference call và cấu hình vận hành vẫn không có bản ghi mới.

Toàn bộ 286 test Admin, analyzer và build web-local PASS; localhost:8081 phục vụ
đúng hash JS mới và backend 8000 trả 200. 26 test backend/API/staging, 67 hồi quy
và 79 schema check PASS; sửa tương thích Cloud có 15 test tái hiện quyền thật
và 79 schema check PASS. CI code `eef2f2e` PASS; CI bản sửa `328d5b6` còn đang chạy.

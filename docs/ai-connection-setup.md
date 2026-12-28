# Kiểm tra và bật kết nối AI

**Luồng cũ, được thay trên form/drawer bởi [Kiểm tra kết nối](ai-connection-check.md)**
theo phạm vi owner rút gọn ngày 2026-12-28. Giữ API/job/migration đã có để tương
thích và bảo toàn lịch sử; không tiếp tục mở rộng quyền ký ngân sách cho thao tác
kiểm tra kết nối. Cờ nhận setup job vẫn tắt.

Admin có một thao tác chính **Kiểm tra và bật** trên form và drawer kết nối.
Form lưu một phiên bản nháp trước; lỗi kiểm tra không xóa phiên bản hay khóa đã
lưu. Người dùng không nhập budget ID, permit ID, acceptance ID, hash hoặc mã tác
vụ. Nút Lưu kết nối vẫn chỉ lưu nháp. Không tự bắt đầu kiểm tra khi mở trang.

## Luồng thực thi

1. POST `provider-versions/{id}/check-and-enable` nhận body rỗng và Idempotency-Key;
   máy chủ lấy admin/session đã xác minh, môi trường và operation epoch hiện tại.
2. Coordinator chuyên biệt claim yêu cầu có lease/thời hạn. Mất quyền admin,
   đổi operation head hoặc hết hạn thì không được tiếp tục.
3. Dùng lại proof thật còn hợp lệ. Nếu chưa có, chọn permit hợp lệ từ ngân sách
   PROVIDER_TEST hiện tại đã ký. Chạy tối đa hai probe độc lập qua worker thật:
   PLAN/GENERATE hoặc EMBEDDING_SINGLE/EMBEDDING_BATCH. Claim theo đúng job ID,
   không lấy nhầm job khác, không retry yêu cầu đã gửi ra ngoài. Chỉ gửi input
   tổng hợp, không gửi dữ liệu người học/ngân hàng câu hỏi.
4. Dùng acceptance **đã được operator cấp** cho chính các quan sát đó để gọi cơ
   chế xác minh hiện có. Worker không ký chính sách, cấp permit, xác nhận chất
   lượng nội dung hoặc tự tạo capability approval. Quan sát thật trong một giờ
   được dùng lại khi thử lại; proof/acceptance vẫn phải qua đầy đủ guard hiện tại.
5. Tìm cấu hình đủ điều kiện đã gắn chính provider này. Chỉ có một bản nháp hợp
   lệ mới được chọn tự động; nhiều bản nháp trả lỗi rõ ràng. Xem tác động rồi
   gọi guarded activation với CAS trên operation epoch. Cấu hình ACTIVE đã hợp
   lệ được dùng lại. Không tạo cấu hình RAG giả để vượt điều kiện.
6. FINISH chỉ ghi thành công nếu cấu hình thực sự ACTIVE, gắn đúng provider và
   vẫn qua `ai_activation_scope` trong transaction. UI chỉ đọc trạng thái bằng
   GET; đóng drawer/đổi tài khoản thì dừng poll và bỏ phản hồi cũ.

GET không ghi dữ liệu hoặc gọi provider. POST không trực tiếp gọi mạng. Không có
daemon khởi chạy trong API. Không coi `/models`, HTTP 200 hay synthetic contract
là bằng chứng vận hành. Provider TEST không hiện `enabled_for_app=true`.

## Thiết lập máy chủ một lần

Mặc định `AI_CONNECTION_SETUP_ENABLED=false`: máy chủ từ chối nhận job thay vì
để người dùng đợi một worker chưa được thiết lập. Chỉ bật cờ sau khi:

- Migration `20261226160000_ai_connection_setup.sql` và
  `20261227000000_ai_connection_setup_indexes.sql` đã được duyệt/áp dụng.
- Login worker riêng và file cấu hình riêng được operator thiết lập; không đưa
  DSN operator hoặc khóa ký vào tiến trình API. Mẫu không chứa bí mật nằm ở
  `deploy/ai-connection-worker.env.example`. Worker không cần khóa ký chính sách.
- Có signed test budget/permit phù hợp môi trường, admin, provider/hash, model,
  thời hạn và hạn mức. Hai probe là hai request đã giới hạn; giới hạn token của
  giao thức không phải cam kết chi phí tiền tệ của gateway.
- Operator đã duyệt acceptance gắn quan sát thật. Đây là bước cấu hình server,
  không phải biểu mẫu yêu cầu người dùng nhập ID. Không tự tạo attestation.
- Có đầy đủ cấu hình vận hành: generation, embedding, execution permits, index
  có nguồn/chất lượng hợp lệ và chính sách ứng dụng. Worker không suy ra chất
  lượng tìm kiếm từ một lần kiểm tra kết nối.

Chạy bằng Python của backend:

```powershell
python scripts/connection_setup_worker.py --config <private-worker-env> --allow-live-provider-cost --loop
```

Quyền và hạn mức được provision qua công cụ operator hiện có, độc lập với worker.
Không truyền bí mật qua command line hoặc log. Chỉ in status/phase/result code.

## Trạng thái triển khai của luồng cũ

Phần ngân sách/kích hoạt bên dưới là lịch sử của phạm vi cũ. Với yêu cầu rút gọn
sau đó, không cần tiếp tục xin quyền ký budget: [luồng kiểm tra kết nối](ai-connection-check.md)
đã kiểm tra GET `/models` thật thành công và không kích hoạt vận hành.

Ngày 2026-12-28, sau khi owner cho phép và CI commit `717ce85` PASS, hai migration
đã áp dụng lên Cloud với đúng version gốc. Quyền SET/INHERIT/CREATE tạm dùng cho
owner nội bộ được khôi phục trong cùng transaction và kiểm tra khớp trước commit.
Đối chiếu sau áp dụng xác nhận FORCE RLS, không có quyền đọc trực tiếp cho client
và không thiếu index khóa ngoại. Các số lượng dữ liệu được bảo vệ giữ nguyên.

Login provider worker riêng đã thiết lập và chạy một lượt hàng đợi trống thành
công. Chưa đăng ký test budget, chưa tạo job/gọi API thật, chưa bật cờ tiếp nhận
job hay kích hoạt AI. Trust hiện tại chỉ cho khóa operator ký SECURITY. Automatic
approval review chặn mở rộng khóa đó sang BUDGET vì cần phê duyệt cụ thể thay đổi
quyền lâu dài; lệnh bị chặn chưa thực thi. Phương án tiếp theo là signer riêng chỉ
cho BUDGET trong môi trường local và một permit đúng provider/admin, tối đa hai
probe trong một giờ. Không đưa khóa ký vào worker hoặc bỏ qua guard hiện có.

Môi trường local hiện chưa có cấu hình vận hành hay RAG index. Kiểm tra kết nối
thật không thay thế các điều kiện vận hành này và không phải nghiệm thu AI/RAG.

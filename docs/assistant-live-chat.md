# Chat thật trên AI Agent Mobile

`feat/mobile-live-assistant` xếp trên PR #77 (`f5b8dfc`). Chat dùng provider
GENERATION/Chat Completions đã lưu trên Admin, pin rõ bằng cấu hình server
`AI_CHAT_PROVIDER_ID`; mặc định `AI_CHAT_ENABLED=false`. Khóa vẫn mã hóa ở
PostgreSQL và chỉ được giải mã trong backend. Mobile không chọn endpoint/model
hoặc nhận key, system prompt, reasoning_content/tool payload từ nhà cung cấp.

POST `/v1/assistant/chat` cần Supabase access token và Idempotency-Key UUID.
Body chỉ có messages user/assistant xen kẽ, bắt đầu/kết thúc bằng user, tối đa
15 message thực tế, 4.000 ký tự/message và 12.000 ký tự tổng. Backend thêm system
prompt của sản phẩm, không đưa hồ sơ/đáp án/kết quả đánh giá vào context.
Mobile giữ hội thoại trong bộ nhớ theo tài khoản; chưa đồng bộ lịch sử nhiều
thiết bị hoặc stream token. Không có fallback câu trả lời mẫu khi API lỗi.

Chat là bề mặt hội thoại riêng, không phải PLAN/GENERATE theo evidence của
Assessment/Learning. Không tạo proof, hiệu chuẩn, theta, operation ACTIVE hoặc
thay các guard AI/RAG cũ. `assistant_chat_requests` là receipt riêng có FORCE
RLS, không grant client đọc trực tiếp; không ghi user prompt, chỉ hash/session,
trạng thái và reply. Context đã mã hóa chỉ role Agents được nhận sau kiểm tra
tài khoản ACTIVE, đúng environment/provider-purpose/lifecycle. Không cần mở
USAGE schema Auth cho owner hoặc mở rộng trust sang BUDGET.

Chính sách signed SECURITY gốc và hiện tại vẫn phải hợp lệ: đúng URL/profile,
giới hạn chặt nhất và hợp mạng bị cấm. Dùng lại transport pin DNS/TLS, không
proxy env, redirect, retry, tools hoặc arbitrary headers. Client chỉ có body
user/assistant, không nhận input system/model/token-budget từ client. Cấu hình
1024 output token, thời hạn mạng 45 giây; pool giới hạn hai request/process,
SQL khóa theo user bảo đảm tối đa một request đang chạy và 6 request/phút.
Các instance cùng DB vẫn dùng chung rate/idempotency. Không giữ DB transaction
hoặc connection khi gọi provider. Provider/state/quyền được kiểm tra lại sau I/O.

Mỗi key chỉ có một lần gọi provider. Reply thành công lưu trước khi trả; cùng
key/body/user/session đọc lại reply. Key khác body hoặc session bị chặn. Một
request RUNNING quá 90 giây trở thành FAILED/outcome_unknown khi đọc lại, không
gửi lần hai. Lỗi trả code an toàn; không lộ header/khóa/nội dung lỗi upstream.
Nội dung reasoning/tool không render; chỉ message assistant có content hợp lệ.

Local: áp migration `20261228055724_assistant_live_chat.sql`, đặt hai biến chat
server, khởi động lại backend. Không thay cấu hình/build production. Android
dùng `scripts/debug-android.ps1 -DeviceId emulator-5554 -ConfigPath config/development.json -Route /ai`
để dùng adb reverse localhost:8000 và giữ hot reload. Không uninstall/wipe data.

Kiểm tra fixture: SQL/crypto/rate/idempotency/HTTP auth và transport thực với I/O
giả; widget/controller/repository test riêng. Các kiểm tra này không chứng minh
API thật hoặc Pixel đã gửi/nhận thật; ghi riêng kết quả thực tế khi triển khai.

## Trạng thái triển khai local ngày 2026-12-28

CI PASS đúng code HEAD `de73ab5` (run `52237856509`). APK debug đã build/cài
trên Pixel API 33, app đang chạy với hot reload và adb reverse cổng 8000.
Backend 8000 và Admin 8081 trả HTTP 200. Chưa kiểm tra tương tác chat trên máy.

Owner đã cho phép migration chat, bật local và một tin thử. Migration
`20261228055724` đã được ghi vào lịch sử Supabase. RLS và FORCE RLS đều bật;
quyền SET/CREATE tạm của owner đã khôi phục, không mở quyền schema Auth.
Số tài khoản/câu hỏi/khung/kết quả trước và sau không đổi; chưa có chat receipt.

Kết nối database riêng của Agents chưa được cấu hình: `AGENTS_DATABASE_URL`
trống và `tn_agents_api` còn NOLOGIN. Auto-review đã chặn bật LOGIN/đặt mật khẩu
cho role hosted vì cần owner phê duyệt thay đổi quyền truy cập lâu dài này.
Không dùng role khác để vượt chặn. Chat giữ tắt; chưa có suy luận thật được gửi.
Sau khi được phép, thiết lập login chỉ thuộc `tn_agents`, giữ NOSUPERUSER,
NOBYPASSRLS, NOINHERIT, NOCREATEDB, NOCREATEROLE; lưu DSN riêng ở backend local,
thử một tin bằng receipt ID đã giữ rồi mới bật cấu hình chat local nếu thành công.
Không thay cấu hình production hoặc mở rộng trust ký policy.

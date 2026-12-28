# Chat thật trên AI Agent Mobile

`feat/mobile-streaming-assistant` xếp trên PR #78 (`4b49ad4`), tiếp nối
`feat/mobile-live-assistant` trên PR #77 (`f5b8dfc`). Chat dùng provider
GENERATION/Chat Completions đã lưu trên Admin, pin rõ bằng cấu hình server
`AI_CHAT_PROVIDER_ID`; mặc định `AI_CHAT_ENABLED=false`. Khóa vẫn mã hóa ở
PostgreSQL và chỉ được giải mã trong backend. Mobile không chọn endpoint/model
hoặc nhận key, system prompt, reasoning_content/tool payload từ nhà cung cấp.

POST `/v1/assistant/chat` cần Supabase access token và Idempotency-Key UUID.
Body chỉ có messages user/assistant xen kẽ, bắt đầu/kết thúc bằng user, tối đa
15 message thực tế, 4.000 ký tự/message và 12.000 ký tự tổng. Backend thêm system
prompt của sản phẩm, không đưa hồ sơ/đáp án/kết quả đánh giá vào context.
Rule hội thoại định hình AI là trợ thủ IterPrep: xưng mình–bạn, trả lời đúng
ý trước, điều chỉnh độ dài theo câu hỏi, giải thích dễ hiểu và gợi ý bước tiếp
theo vừa sức. Có thể hướng dẫn dùng các tab, ôn tập, mục tiêu và gỡ vướng;
chỉ hỏi một câu làm rõ khi cần, không lặp bài giải sau lời cảm ơn. Không
dùng lời đệm suồng sã như “ừ/ừm/ờ” để xác nhận. Không
mặc định mở đầu bằng lời đồng tình/khen hoặc đổi sang lặp “dạ/vâng”; trả lời
thẳng, lịch sự theo ngữ cảnh và điều chỉnh khi người dùng góp ý. Không bịa
tên nút/quy trình, dữ liệu cá nhân hay hành động đã làm; giới hạn tool chỉ
giải thích ngắn khi liên quan. Không yêu cầu mật khẩu/API key/mã đăng nhập.
Mobile giữ hội thoại trong bộ nhớ theo tài khoản; chưa đồng bộ lịch sử nhiều
thiết bị. Không có fallback câu trả lời mẫu khi API lỗi.

Mobile dùng POST `/v1/assistant/chat/stream` với cùng body/auth/idempotency;
route JSON cũ vẫn giữ tương thích. Response SSE chỉ có event JSON `delta`
(request_id/text), `done` (receipt cuối) hoặc `error` (code cho phép). Provider
được gọi với `stream=true`; parser UTF-8/SSE nhận từng frame, chỉ chuyển
`choices[0].delta.content`, bỏ reasoning/usage/metadata, từ chối tool calls.
Tổng byte, kích thước frame/JSON, độ dài nội dung, deadline và mạng pin giữ
giới hạn hiện có. Chấp nhận `[DONE]` sau finish reason hợp lệ hoặc EOF sạch
sau `finish_reason=stop/length`; thiếu finish/truncated frame vẫn báo lỗi.
Giữ lại phần hậu tố có thể là tiền tố khóa để chặn key bị chia qua nhiều frame.

Text xuất hiện ngay khi có delta thật, không dùng timer tạo hiệu ứng gõ chữ.
Bấm gửi chuyển nút thành icon dừng trong lúc busy, kể cả đang chờ delta đầu.
Bấm dừng gửi tín hiệu cancellation tới Dio ngay (cả khi chờ response headers),
hủy consumer stream và bỏ các phản hồi đến muộn. Giữ phần trả lời đã hiện,
tin người dùng và draft đang soạn; hiện “Đã dừng trả lời”, trở lại nút gửi.
Đây là dừng yêu cầu, không phải resume từ token cũ; partial không trở thành
context hoàn chỉnh hoặc receipt thành công giả. Không tự gọi lại provider.
Bong bóng AI có nền surface theo theme kem/navy. Khi chưa có delta mới hiện
loader hội thoại; editor được xóa ngay khi submit hợp lệ. Khi có
delta, bong bóng Markdown/code cập nhật; chỉ hiện sao chép sau `done` thành
công. Phần trả lời bị ngắt vẫn hiện kèm lỗi, không được đưa vào context hoàn
chỉnh cho lần gửi kế tiếp. Retry cùng key đọc receipt, không gọi lại provider.
Logout loại phản hồi muộn. Chạm editor giữ vị trí đọc; delta mới kéo về cuối.

Route SSE đóng generator/provider khi client disconnect. FINISH lỗi được
ghi nếu còn quyền; mất quyền/DB thì receipt hết hạn như trước. Kiểm tra lại
account/provider/policy mỗi tối đa một giây khi có dữ liệu và trước FINISH.
Không giữ transaction/connection PostgreSQL trong lúc chờ mạng. Cache-Control
no-store và X-Accel-Buffering no được đặt cho stream. Cách đọc mạng dùng
[HTTPcore stream](https://www.encode.io/httpcore/quickstart/#streaming-responses);
không thay SDK/provider hoặc luồng quyền.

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
Số tài khoản/câu hỏi/khung/kết quả trước và sau không đổi.

Sau khi auto-review yêu cầu phê duyệt riêng, owner đã cho phép bật LOGIN,
đặt mật khẩu cho `tn_agents_api` và lưu kết nối riêng ở backend local.
Đã xác minh role chỉ thuộc `tn_agents`, giữ NOSUPERUSER, NOBYPASSRLS,
NOINHERIT, NOCREATEDB, NOCREATEROLE; connection limit 4. Không đưa DSN/khóa
vào source, Mobile, PR hoặc tài liệu.

Đã gửi đúng một tin chào bằng tiếng Việt qua ChatService và provider thật,
dùng receipt ID được giữ từ lần chuẩn bị: SUCCEEDED, reply 58 ký tự, database
có đúng một chat receipt thành công. Đây là kiểm tra service tới provider,
không phải kiểm tra HTTP bằng phiên đăng nhập Mobile hoặc thao tác giao diện.

Chỉ sau thành công mới đặt `AI_CHAT_ENABLED=true` và pin provider trong
backend local, rồi khởi động lại uvicorn debug. App factory nạp enabled=true,
database Agents và provider đúng; backend/Admin trả 200, POST chat thiếu
đăng nhập trả 401 mà không gọi AI. Pixel vẫn chạy bản debug với adb reverse;
giữ phiên hot reload để owner thử chat. Không thay cấu hình production hoặc
mở rộng trust ký policy.

## Xác minh streaming

Đã gọi API thật qua service/transport SSE với một tin chào ngắn: SUCCEEDED,
14 delta, delta đầu ở 6,223 giây và hoàn tất ở 6,858 giây. Hai lần thử trước
đã nhận delta nhưng kết thúc FAILED vì gateway không gửi sentinel `[DONE]`;
đã bổ sung EOF sạch sau finish_reason hợp lệ và regression cho trường hợp này.
Giữ nguyên các receipt thất bại, không đổi trạng thái chúng thành thành công.
Đây là service-to-provider thật; không phải thao tác HTTP có phiên Mobile
hoặc xác minh giao diện Pixel. Không có migration/quyền mới hay deploy production.

Hồi quy streaming: 311 test backend/transport (gồm ASGI disconnect, SQL/auth,
replay, frame/UTF-8/secret split/truncation), 728 test Mobile và analyzer PASS;
Ruff check/format PASS. Schema không đổi, không cần migration mới. Backend local
đã khởi động lại, health 200 và route SSE thiếu Auth trả 401. Pixel hiện tắt;
QEMU thoát 0xc0000135 trước khi khởi động nên chưa xác minh UI trên thiết bị.
`flutter build apk --debug --no-pub --dart-define-from-file=config/development.json`
đã PASS (assembleDebug 222,6 giây), tạo `mobile/build/app/outputs/flutter-apk/app-debug.apk`.
APK này dùng API local; chưa cài trên Pixel và không thay build/config production.

### Cập nhật xác minh Pixel

Đã tìm đúng lỗi launcher: loader trace ghi ngữ cảnh packaged Codex chỉ tìm
DLL trong package/executable/System32, bỏ các thư mục thư viện SDK. Thiết lập
desktop-app policy ENABLE_PROCESS_TREE cho helper SDK theo
[Windows process attribute](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-updateprocthreadattribute)
đã cho QEMU chạy theo runtime desktop thông thường; không sửa SDK, registry,
token hay dữ liệu AVD. Pixel `IterPrep_Pixel5_API33` boot xong, cửa sổ hiện hữu.

APK build mới dùng debug key C: khác key portable E: của bản đang cài. Đã
đối chiếu certificate SHA-256 rồi ký bản nâng cấp bằng đúng debug key portable,
`adb install -r` SUCCESS, giữ app/data hiện có; không uninstall/wipe.
Đã mở Activity với route `/ai`, app process chạy, reverse 8000 và backend
health 200, attach Flutter hot reload thành công. Đây là kiểm tra launch/install/
attach, chưa thao tác gửi chat trên giao diện hoặc xác minh phản hồi từ Pixel.

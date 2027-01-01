# Trạng thái khung phát triển

`style/mobile-learning-refresh` xếp trên PR #86 (`cdea0b3`): Ôn tập có minh họa
sách mở, mục tiêu nhỏ căn trái, nội dung mở đầu gọn và thao tác chính rõ hơn.
Tổng quan plan ACTIVE/còn hiệu lực đếm nhiệm vụ COMPLETED; SKIPPED không tính,
bản nháp/plan hết hiệu lực không hiện tiến độ đang học. Chi tiết dùng disclosure
màu theme; giữ đúng nguồn, scope, consent, readiness và controller hiện có.
253 regression Learning/luồng người học/App và full analyzer PASS. Đã xem
preview synthetic sáng/tối, chữ lớn/xoay ngang/giảm chuyển động có regression.
Xem [thiết kế Ôn tập](mobile-learning-refresh.md); chưa nghiệm thu native iOS/FPS.

`feat/mobile-assessment-pull-refresh` xếp trên PR #85 (`25f7b22`): kéo xuống ở
đầu màn Đánh giá dùng CupertinoSliverRefreshControl hiện có để tải lại điều
kiện và phiên. Nút reload dùng cùng callback; chờ cả hai lượt đọc hoàn tất.
Đang gửi thao tác/tải dữ liệu thì không tạo lượt đọc khác. Lỗi vẫn hiển thị
qua provider; spinner kết thúc để người dùng thử lại. Không tự bắt đầu, gửi
đáp án hoặc đổi trạng thái bài làm. Gateway đánh giá lại giữ luồng riêng.
61 regression Assessment/điều hướng và full analyzer PASS, gồm gesture sáng/tối,
hai lượt đọc hoàn tất lệch nhau, chặn gửi lặp và hồi phục khi tải lỗi.

`style/mobile-assessment-welcome` xếp trên PR #84 (`284ed62`): màn mở đầu
Đánh giá có mục tiêu gọn, minh họa vector sổ tay/la bàn, lời dẫn ngắn và nút
bắt đầu trước phần hướng dẫn. Ba lợi ích dùng icon; lưu ý thăm dò vẫn hiện,
chi tiết cách gửi/tạm dừng mở theo yêu cầu. Chuyển động xuất hiện 280 ms một
lần, tắt khi hệ thống yêu cầu giảm chuyển động. Giữ app bar, Google Sans và
palette sáng/tối. Không đổi readiness, controller, API, dữ liệu hoặc chấm điểm.
57 regression Assessment/điều hướng và full analyzer PASS; đã xem preview
synthetic sáng/tối, gồm shell thật 375px. Màn nhỏ, xoay ngang và chữ 2x có
regression. Chưa nghiệm thu native iOS hoặc đo FPS thiết bị.

`feat/mobile-consistent-app-bars` xếp trên PR #83 (`ba0a40d`): AppPage mặc định
có app bar tên màn/Back; AI Agent, login và onboarding được tích hợp riêng.
Home không có app bar riêng; logo, chuông và lời chào nằm trong banner nâu
cuộn cùng nội dung. Bổ sung
regression tab/header, safe area/pull-to-refresh và viewport thấp; không đổi
API, controller nghiệp vụ hay dữ liệu. Xem [phạm vi](mobile-navigation-bars.md).
Full Mobile 756 test và analyzer PASS ở bản thêm app bar; kiểm tra preview
sáng/tối và hành vi bàn phím chat, back, safe area, cỡ chữ lớn. Android release
build PASS. Sau chỉnh Trang chủ: 48 regression Home/điều hướng và full analyzer
PASS; đã xem lại preview Home sáng/tối.

`style/mobile-assessment-learning-flow` xếp trên PR #82 (`50af855`): Mobile có
thẻ giới thiệu đánh giá theo mục tiêu, kết quả tách phản hồi thăm dò/kết quả đã
công bố và lối sang Ôn tập giữ đúng scope. Màn chưa có lộ trình giải thích bước
tiếp theo và dẫn về Đánh giá khi thiếu bằng chứng. Không đổi engine, migration,
tham số, quyền hoặc tự gọi AI. Xem [phạm vi và kiểm tra](mobile-assessment-learning-flow.md).
Toàn bộ Mobile 755 test PASS; analyzer PASS. Preview synthetic sáng/tối, màn nhỏ,
xoay ngang và chữ 2x đã kiểm tra; AI/RAG thật và iOS không nằm trong nghiệm thu này.
Follow-up AppNavigationBar cố định cho Đánh giá: tên màn và hai thao tác nằm
trên thanh riêng; AppPage nhận navigationBar tùy chọn. 199 regression liên quan
và full analyzer PASS; preview sáng/tối đã kiểm tra.

`feat/mobile-streaming-assistant` xếp trên PR #78 (`4b49ad4`): Mobile nhận
SSE delta từ provider thật qua backend, AI có bong bóng surface/Markdown,
không giả typewriter, không đưa partial bị ngắt vào context hoàn chỉnh.
Giữ auth/policy/DNS/TLS/rate/idempotency, đóng upstream khi disconnect và
kiểm tra quyền trước FINISH. Không đổi migration/quyền/production.
Đã PASS 728 test Mobile, analyzer, 311 test backend/transport và Ruff. API thật
SUCCEEDED qua 14 delta (đầu 6,223 s, hoàn tất 6,858 s); các lần thử bị lỗi
định dạng kết thúc được giữ nguyên trong lịch sử. APK debug development đã
build PASS. Sau khi khắc phục ngữ cảnh DLL của tiến trình Codex đóng gói,
Pixel cũ đã boot; APK ký đúng debug key cũ được cài bằng upgrade giữ dữ liệu,
mở `/ai` và attach Flutter hot reload. Backend local health 200, adb reverse
8000 hoạt động. Chưa xác minh thao tác gửi/nhận từ giao diện Pixel.
Xem [chat và streaming](assistant-live-chat.md).

`feat/mobile-live-assistant` xếp trên PR #77 (`f5b8dfc`), nối AI Agent với backend
chat riêng và provider đã lưu. Đã triển khai luồng gửi/nhận qua repository, loader/error,
giữ draft và chống nhận phản hồi sau logout. Key chỉ ở backend, không ghi kết
quả đánh giá hoặc tự hiệu chuẩn. Đã PASS 305 test backend/transport liên quan,
79 schema check, 31 test Mobile liên quan, toàn bộ 713 test Mobile và analyzer.
CI PASS đúng code HEAD `de73ab5`. Đã áp migration chat lên Supabase ngày
2026-12-28, giữ nguyên số tài khoản/câu hỏi/khung/kết quả. APK debug đã cài và
chạy trên Pixel, giữ phiên hot reload và adb reverse tới backend local.
Owner đã cho phép riêng LOGIN giới hạn cho `tn_agents_api`; kết nối Agents
đã lưu ở backend local. Một tin thử qua service/provider thật SUCCEEDED, có
đúng một receipt thành công. Đã bật chat local và khởi động lại backend;
health 200, app factory nạp đúng provider và route thiếu đăng nhập trả 401.
Chưa xác minh gửi/nhận từ giao diện Pixel; production không thay đổi.
Xem [chi tiết](assistant-live-chat.md).

`feat/ai-connection-test` xếp trên PR #76 (`803db7c`), rút phạm vi form/drawer về
**Kiểm tra kết nối** theo yêu cầu owner. Gọi `/models`, kiểm tra model đã chọn,
toast kết quả ngay; không poll, không tạo job, không cần worker/budget/RAG và
không kích hoạt AI. Khóa đã lưu chỉ được dùng ở backend qua helper kiểm tra Admin.
Đã PASS 26 test backend liên quan, 67 hồi quy, 79 database, toàn bộ 286 test
Admin, Flutter analyzer và build web-local. CI code `eef2f2e` PASS. Hai migration
helper đã áp Cloud; bản sửa tương thích không cần USAGE Auth có thêm 15 test
đúng điều kiện Cloud và 79 schema check PASS, CI commit `328d5b6` đang chạy.
Kiểm tra thật ngày 2026-12-28 trả CONNECTED, có model đã chọn trong 484 model.
Đối chiếu số lượng dữ liệu được bảo vệ khớp trước/sau; không có job, budget,
inference hay activation mới. Admin 8081 phục vụ đúng hash build mới, backend
8000 trả 200. Không mở rộng trust ký chính sách hoặc cấp quyền schema Auth.
Xem [chi tiết](ai-connection-check.md).

Giai đoạn cũ `feat/ai-one-click-activation` phụ thuộc PR #75 (`92ce8be`). Form/drawer từng có một
thao tác Kiểm tra và bật; job theo admin/session, poll chỉ đọc, claim đúng probe,
guarded verification/activation và thông báo thiếu cấu hình bằng ngôn ngữ dễ hiểu.
Coordinator chỉ dùng các quyền đã được operator cấp; không ký chính sách hay tự
phê duyệt capability, không tạo cấu hình RAG giả. Mặc định tắt tiếp nhận job cho
đến khi máy chủ có worker và các điều kiện thật. Ngày 2026-12-28 đã áp hai migration
Cloud, thiết lập login/worker riêng và kiểm tra hàng đợi trống; dữ liệu giữ nguyên.
Chưa gọi API thật/bật cấu hình: quyền ký budget còn chờ duyệt cụ thể, chưa có
cấu hình vận hành/RAG index. Toàn bộ CI commit `717ce85` PASS; kiểm tra cục bộ
bổ sung gồm 79 database, 8 staging inspection và 20 setup/API PASS.
Xem [chi tiết](ai-connection-setup.md).

`style/ai-provider-simple-details` phụ thuộc PR #74 (`1ea4303`), rút gọn chi tiết
dịch vụ AI: chỉ hiện model/kết nối/khóa đã lưu, không lặp thanh điều hướng hay
hiện UUID/hash mặc định. Công cụ vận hành và metadata ở accordion; thao tác ngừng
dịch vụ/thu hồi khóa ở menu ba chấm, giữ xác nhận tác động. Lưu kết nối nháp dùng
một lần nhấn, không tự kích hoạt; chỉnh sửa vẫn tạo phiên bản mới. 50 kiểm tra
UI/drawer và Dart analyzer PASS; đã xem ảnh fixture sáng/tối và kiểm tra drawer
không vượt nửa màn hình. Không đổi backend, quyền, dữ liệu hay điều kiện xác minh.

`feat/ai-provider-model-catalog` phụ thuộc PR #73 (`a84cc0d`), thêm tự tải danh
sách model khi nhập địa chỉ/API key mới: debounce 800 ms, ô nhập có tìm kiếm/chọn
và luôn cho nhập tay. Backend chỉ gọi `GET /models` tại địa chỉ được policy hiện
tại cho phép, dùng transport pin DNS/TLS/giới hạn có sẵn; không lưu khóa hay tạo
bằng chứng kiểm tra. Đổi kết nối/phiên loại bỏ phản hồi cũ. 441 kiểm tra backend,
275 kiểm tra Admin, Ruff, analyzer và build local PASS. Test expiry dùng DB chung
được sửa để kiểm tra đúng job và audit một lần, không giả định batch chỉ có một
job. Local 8081 đã phục vụ đúng hash build mới, backend 8000 trả 200. Chưa thử
bằng khóa thật, không triển khai production hoặc kích hoạt dịch vụ AI.

`fix/ai-provider-model-alias` phụ thuộc PR #72 (`3d56cf4`), cho phép tên model
gateway có dấu ngoặc như `cx/gpt-5.6-luna(max)` qua draft, permit và runtime.
Tên vẫn giữ nguyên trong JSON, tối đa 200 ký tự; không mở rộng URL hay quyền gọi
dịch vụ. Lỗi định dạng model trả mã riêng để Admin chỉ rõ ô cần sửa, không trả
input hoặc khóa. 99 kiểm tra backend và 56 kiểm tra Admin PASS; Ruff và analyzer
PASS. Chỉ cập nhật local, chưa gọi AI hoặc triển khai production.

`style/mobile-home-dashboard-hierarchy` phụ thuộc PR #67 (`f31a1ff`), gom mục
tiêu và bước tiếp theo vào một thẻ sáng với nút nâu, đặt trước phần tổng quan.
Hai chỉ số dùng chung một panel nhỏ; nhãn trạng thái trống bớt nổi bật, các lối
tắt dùng icon trên nền nhẹ thay vì ba thẻ viền. Giữ nguyên dữ liệu, các guard,
route và ưu tiên khôi phục/tiếp tục học. 44 kiểm tra Home/Notifications/next-task
PASS; analyzer PASS. Đã xem preview sáng/tối, kiểm tra chữ lớn/xoay ngang và ảnh
Pixel sau hot reload. Không build/cài APK mới hoặc triển khai production.

`feat/mobile-home-mini-dashboard` phụ thuộc PR #66 (`66d60a5`), thay Trang chủ
bằng mục tiêu gọn, hai ô tổng quan phiên/nhiệm vụ, bước tiếp theo, ba lối tắt và
bản ghi đánh giá gần nhất. Provider Home ghép repository đọc hiện có sau khi
xác minh tài khoản/mục tiêu; không thêm API backend hoặc ghi dữ liệu.
Số câu chỉ thuộc phiên cùng goal, thăm dò có nhãn riêng; nhiệm vụ chỉ đếm COMPLETED
ở lộ trình ACTIVE/cùng goal/còn dùng được. Không tính SKIPPED là hoàn thành,
không coi lỗi là số 0, không suy ra tổng lịch sử hoặc điểm năng lực từ các số đếm.
Kéo làm mới chờ goal/phiên/lịch sử và giữ tối thiểu 1,5 giây; luồng nhiệm vụ,
khôi phục yêu cầu đang chờ và điều kiện đánh giá cũ được giữ.
44 kiểm tra riêng và full Mobile 709 PASS; analyzer/format PASS. Preview sáng/tối,
chữ lớn, xoay ngang đã kiểm tra; hot reload và ảnh Pixel xác nhận dashboard mới.
Giữ phiên debug, chưa build/cài APK mới hoặc nghiệm thu iOS/hiệu năng máy thật.

`feat/mobile-notifications-screen` phụ thuộc PR #65 (`1f4df75`), hạ cụm logo/tên,
thêm nút chuông 48px bên phải và route `/notifications` ngoài shell. Lời chào
dùng cỡ 18px, cách cụm logo 6px. Màn mới có minh họa vector, Back/Về Trang chủ
hoạt động; trạng thái “Thông báo sắp có mặt” nêu rõ phần dữ liệu chưa kết nối.
Chưa có inbox API/push, badge chưa đọc hoặc dữ liệu thông báo thật.
Full Mobile 705 PASS cho tính năng Thông báo; 40 kiểm tra Trang chủ/Thông báo
PASS lại sau chỉnh khoảng cách/cỡ chữ cuối. Analyzer/format PASS. Preview sáng,
tối/chữ 2x/xoay ngang đã xem; hot restart nạp route mới lên Pixel, sau đó giữ
debug và hot reload các chỉnh sửa nhỏ. Chưa nghiệm thu iOS.

Header hiện tại trên `style/mobile-home-greeting` (phụ thuộc PR #64, `5e8fd2f`)
đã bỏ hai nút tròn và mô tả phụ. Lời chào giữ tên Auth, đổi theo sáng/trưa/chiều/
tối bằng giờ địa phương, cập nhật mỗi phút. Giữ nguyên nền nâu, logo, font và
pull-to-refresh. 35 kiểm tra Trang chủ và full Mobile 700 PASS; analyzer/format
PASS. Hot reload và ảnh Pixel xác nhận giao diện mới; chưa kiểm tra iOS.

Theo ảnh tham khảo owner khoanh riêng header, `style/mobile-home-curved-header`
(phụ thuộc PR #63, `a79bbfd`) thay lời chào lớn bằng banner sát mép, đáy cong và
họa tiết chéo. Header dùng nâu thương hiệu và chữ kem theo yêu cầu owner;
giữ palette, logo và font Google Sans của IterPrep.
Lời chào theo Auth; hai nút mở màn AI Agent/Cá nhân hiện có. Nội dung học tập,
guard và dữ liệu không đổi. Status bar có nền nâu cố định để không mất tương
phản lúc banner cuộn ra khỏi màn hình. Full Mobile 697 PASS; analyzer/format PASS.
Preview synthetic sáng/tối đã xem; ảnh Pixel xác nhận bản nâu cuối cùng sau
hot reload. Giữ phiên debug, không build/cài APK mới; chưa kiểm tra iOS.
Follow-up sửa khoảng nền kem lộ ra khi kéo xuống: nền phía trên banner giãn
theo overscroll cùng màu nâu, thu về khi thả tay; không đổi physics.
Theo yêu cầu tiếp theo, thêm loading màu kem bằng CupertinoSliverRefreshControl
khi kéo đủ ngưỡng, chờ lượt đọc mục tiêu thật và giữ tối thiểu 1,5 giây trước khi
thu lại. Request chậm hơn vẫn phải chờ xong, kết thúc cả khi lỗi. Khách
không có refresh control. Regression giữ request pending/thành công/503 và
kéo/nhả sáng/tối đã PASS; giữ debug qua hot restart/hot reload.
34 kiểm tra riêng Trang chủ và full Mobile 699 PASS; analyzer/format PASS.

Trang chủ Mobile được thiết kế lại trên `style/mobile-home-refresh`, phụ thuộc
PR #62 (`c034681`). Lời chào, thẻ bước tiếp theo nền navy, lối tắt học tập và AI
Agent dùng Google Sans/palette hiện có. Giữ nguyên dữ liệu goal/learning, recovery
và route nhiệm vụ; không tạo điểm, tiến độ hoặc phản hồi AI giả.
29 kiểm tra riêng Trang chủ và full Mobile 694 PASS; analyzer/format PASS.
Preview synthetic sáng/tối đã xem; có regression 375px, xoay ngang, chữ 2x và
giảm chuyển động. Hot reload Pixel thành công; ảnh ADB xác nhận Trang chủ mới
với mục tiêu đã lưu. Giữ phiên debug, không build/cài APK mới cho đợt UI này.
Chưa kiểm tra thao tác trên iOS hoặc đo hiệu năng thiết bị thật.

Admin Web dùng Google Sans đóng gói offline, gồm typography chung, component
Kite/Shadcn, biểu mẫu và màn tải HTML ban đầu. Font variable và giấy phép OFL
được giữ trong asset riêng của Admin. Nhánh `style/admin-google-sans` phụ thuộc
PR #61 (`7b2c9a9`); không thay đổi backend, Auth hoặc dữ liệu.
Full Admin 262 PASS; analyzer và format PASS.

Theo yêu cầu owner, `feat/mobile-profile-actions` (phụ thuộc PR #60, `7a5ca81`)
bỏ thẻ mục tiêu và lượt đọc mục tiêu khỏi Cá nhân. Menu thêm lối vào hồ sơ năng
lực, lịch sử đánh giá, chỉnh thông tin cá nhân, trợ giúp và giới thiệu ứng dụng.
`/profile/help` có 6 câu hỏi tìm kiếm/mở rộng được, liên kết tới màn nghiệp vụ
hiện có và phân biệt thăm dò với kết quả chính thức. Không thêm backend/DB,
không đổi guard hoặc tạo tính năng hỗ trợ giả. Pixel debug được hot restart để
nạp route mới, giữ dữ liệu app và phiên debug.
23 kiểm tra Cá nhân/trợ giúp và full Mobile 686 PASS; analyzer/format PASS.
Preview synthetic sáng/tối đã xem; test chữ lớn, bàn phím, route và footer cuộn.
Chưa nghiệm thu thao tác người dùng trên iOS hoặc đo hiệu năng thiết bị.
Follow-up Cá nhân thêm xác nhận đăng xuất; hủy giữ phiên, thành công thay stack
bằng màn login, thất bại giữ phiên và báo lỗi. Không đổi sign-out scope hoặc
cấu hình Auth. Regression kiểm tra cả ba nhánh và không còn Back vào profile
sau khi đăng xuất thành công.
26 kiểm tra Cá nhân/trợ giúp và full Mobile 689 PASS; analyzer/format PASS.
Sau khi mất phiên debug, app mở lại APK cũ nên hot reload trước đó không còn.
Đã build/cài đè APK debug mới bằng `adb install -r`, kiểm tra chữ ký khớp bản cũ
và SHA-256 bản cài khớp `0bb35b89135ef2aabb9467395ffd40ff88b3b30954f9ba5e788cf2a46de90b81`.
Ảnh Pixel sau khi khởi chạy binary mới xác nhận menu mới, không có thẻ mục tiêu,
tài khoản vẫn đăng nhập. Giữ phiên debug mới; không thử đăng xuất tài khoản thật.

Nhánh `feat/mobile-ai-elements` phụ thuộc PR #59 (`6715263`), thay Flyer Chat bằng
`flutter_ai_elements` 0.5.1 (bản Flutter cộng đồng). Lời chào dùng component gốc;
gợi ý là tile Cupertino gọn có icon, tự xếp một cột theo chữ/màn hình. Renderer
nhận dữ liệu cho Markdown/code, copy, nguồn, loading/lỗi. Editor
Cupertino giữ draft và IME, khóa gửi độc lập; không tạo transport/provider call,
không thêm hội thoại giả vào runtime. [Chi tiết](mobile-ai-elements.md).
Preview synthetic sáng/tối đã xem; hot reload lên phiên Pixel hiện có thành công.
Ảnh Pixel chỉ đọc xác nhận màn AI Agent mới và draft còn nguyên, không có phản
hồi mẫu. Full Mobile 678 PASS, analyzer/format PASS; regression gồm rich content,
copy/callback nguồn, màu caption sáng/tối, lọc nội dung nội bộ, IME và đổi account.
Chưa kiểm tra iOS, backend chat/streaming hoặc chất lượng câu trả lời AI thật.

Đợt polish Cá nhân ở `style/mobile-profile-polish` phụ thuộc PR #58 (`81312aa`):
hồ sơ căn giữa với avatar lớn hơn, thẻ navy hiển thị mục tiêu đã lưu, mô tả ngắn
cho lịch sử và giao diện. Dùng lại provider/route hiện có; loading/lỗi/trống và
khách có trạng thái riêng, không thêm thống kê hoặc kết quả đo giả. Preview
synthetic sáng/tối đã xem; Pixel hot reload và ảnh chỉ đọc xác nhận hiển thị
mục tiêu thật Backend Developer/Fresher/Python. Giữ phiên debug và dữ liệu.
15 kiểm tra Cá nhân và full Mobile 666 PASS; analyzer/format PASS. Các tình huống
gồm màn nhỏ/ngang/tablet, sáng/tối, chữ lớn, tải lỗi rồi thử lại, điều hướng và
footer cuộn tới được phía trên tab. Chưa kiểm tra iOS hoặc hiệu năng thiết bị.

Follow-up PR #58 bỏ chú thích phía trên ô chat theo yêu cầu owner, không còn
thêm/bớt slot theo IME để input không bị remount. Regression kiểm tra cùng một
EditableTextState, focus và kết nối bàn phím qua các chiều cao IME: trước sửa
3/3 FAIL do EditableText cũ bị dispose, sau sửa 3/3 PASS. Cập nhật trên chính
nhánh `fix/mobile-assistant-keyboard`, giữ vị trí ô nhập và logic ẩn tab đã có.
Owner đã xác nhận bàn phím giữ ổn định trên Pixel. Bổ sung chạm ngoài ô nhập
để đóng bàn phím bằng action Flutter chỉ trong màn chat; 3 regression kiểm tra
đóng/mở lại, giữ focus khi chạm ô nhập và giữ nguyên draft đều PASS. Đã hot
reload lên Pixel, giữ phiên debug và dữ liệu. Full Mobile 659 PASS, analyzer và
format PASS; thao tác chạm ngoài đã kiểm tra bằng widget test, chờ owner thử
trực tiếp trên Pixel. Chưa kiểm tra IME iOS.

Bản sửa bàn phím AI Agent ở `fix/mobile-assistant-keyboard`, phụ thuộc PR #57
(`203307c`), bỏ resize IME kép giữa shell và page chat. Ô nhập bám bàn phím,
tab/padding tab chỉ ẩn khi AI Agent đang mở IME, hiện lại khi đóng. Composer
gọn hơn trên viewport thấp và giữ draft. Ba regression qua app shell thật
tái hiện lỗi trước sửa; sau sửa 20 kiểm tra liên quan và full Mobile 659 PASS,
analyzer/format PASS. Pixel debug hot reload thành công; ảnh chỉ đọc sau reload
đang ở trạng thái bàn phím đóng và draft còn nguyên. Vị trí IME mở được kiểm
bằng widget regression; chưa nghiệm thu lại IME iOS hoặc đo hiệu năng thiết bị.

Theo yêu cầu owner, toàn bộ Mobile dùng Google Sans từ `AppTypography.family`,
gồm Auth/onboarding, Home, đánh giá, hồ sơ năng lực, lộ trình, luyện tập,
AI Agent và Cá nhân. Các chỗ đặt Be Vietnam Pro trực tiếp đã dùng font chung;
helper font riêng AI Agent được bỏ. Pubspec chỉ đóng gói Google Sans cho chữ,
kèm giấy phép OFL; font/icon hệ thống không đổi. Admin Web cũng dùng Google Sans
theo yêu cầu mới của owner.
Nhánh `style/mobile-google-sans` phụ thuộc PR #56 (`3261209`); không đổi backend,
dữ liệu, màu sắc, kích thước chữ hoặc logic nghiệp vụ.
Full Mobile 656 PASS, analyzer/format PASS; preview Cá nhân light/dark đã xem.
Pixel debug hot reload thành công, giữ phiên debug và dữ liệu; chưa kiểm tra iOS.

UI AI Agent được tách khỏi màn Learning trên nhánh `feat/mobile-assistant-chat-ui`,
phụ thuộc PR #55 (`beb2284`). Dùng Flyer Chat 2.12.0/Core 2.9.1, gồm lời chào,
gợi ý học tập/hỗ trợ, composer và liên kết lộ trình hiện có. Giữ palette,
thử Google Sans riêng màn này theo owner, không thêm tiêu đề navigation. Bản nháp
chỉ ở bộ nhớ, đổi tài khoản sẽ xóa; chưa có chat endpoint nên không gửi tin hoặc
giả phản hồi AI.
Không đổi backend, database, provider hoặc điều kiện công bố kết quả đo.
Regression Mobile 656 PASS, analyzer/format PASS; 47 kiểm tra liên quan bao gồm
bàn phím, đổi tài khoản, điều hướng và bố cục sáng/tối/chữ lớn. Pixel debug đã
hot reload UI và hot restart để nạp font; chưa nghiệm thu chat backend hoặc iOS.

Nhánh `feat/exploratory-assessment-flow` tiếp nối PR #53 hoàn thiện đường thăm dò
Backend Python/Fresher qua chọn mục tiêu, làm bài, khôi phục/tạm dừng và thống kê
đúng/đã làm theo 6 kỹ năng. Dùng API/DTO/controller hiện có; ngân hàng được pin bằng
release riêng, không công bố khung hay gán theta/tham số IRT. Công cụ chỉ đọc
`scripts/prepare-exploratory-release.py` đã đối chiếu 48 họ câu độc lập đã duyệt;
packet riêng chuẩn bị 12 câu/phiên (2/kỹ năng), chưa kích hoạt. Migration
`20261226033723_exploratory_assessment_flow.sql` mới được kiểm tra trên DB disposable,
chưa áp Cloud hoặc deploy backend/Pixel. Không gọi provider hay sửa kết quả đo.
Kiểm tra local: 636 test Mobile, 35 regression backend liên quan và 78 database
PASS; 17 test Assessment/security được chạy lại sau khi thêm thời gian phản hồi.
Analyzer Mobile và Ruff PASS. Đây là kiểm tra fixture/DB disposable, chưa phải
nghiệm thu phiên người dùng trên Pixel hoặc GACAT đã hiệu chuẩn.
APK production release đã build thành công (65.310.027 byte), chưa cài thiết bị.
CI đầu phát hiện Learning thiếu quyền khi dùng chung truy vấn họ câu đã gặp;
đã sửa bằng projection chỉ trả mã họ câu của chính người học, không cấp quyền đọc
phiên/đáp án cho Learning. Kiểm tra bổ sung: 9 test thăm dò/RLS, 35 regression
Learning/Assessment, vòng học synthetic và toàn bộ 78 kiểm tra database PASS.

Mô tả Công nghệ được bổ sung trên nhánh `feat/technology-descriptions`, phụ thuộc
PR #52: form thêm/sửa, bảng, drawer và API Admin dùng cùng trường nullable tối đa
4.000 ký tự; hỗ trợ xóa về trống và giữ nhật ký thao tác. Migration
`20261224193000_technology_descriptions.sql` chỉ thêm cột và bảo vệ mô tả của danh
mục đã công bố như kỹ năng. Owner đã duyệt áp Cloud: 28/28 migration, 10 dòng
Công nghệ cũ và owner/ACL/RLS giữ nguyên. Backup mã hóa riêng bảng, function và
metadata đã kiểm tra giải mã; full dump mới bị timeout, không ghi nhận là thành công.
Admin local/backend đã cập nhật, contract và restricted TLS read PASS; chưa kiểm
tra bằng phiên browser đăng nhập. Không tự điền mô tả. Admin/VPS production chưa
deploy; artifact production và contract Mobile không thay đổi. CI source `ce7e0aa`
PASS; cập nhật trạng thái vận hành trong commit tài liệu tiếp theo.

Khung nháp có thể lưu kỹ năng/trọng số khi chưa có mức theta. Nội dung tiêu chí,
mô tả mức đạt, nguồn nghiên cứu và độ phủ câu hỏi được lưu riêng trong
`frameworks.review_content`, chỉ projection Admin đọc; không dùng làm tham số chấm.
API publication-check và trigger database đều chặn công bố nếu còn theta trống.
Admin hiển thị ghi chú này trong chi tiết khung và giữ trống mục tiêu khi lưu nháp.
Migration và source đang ở nhánh `feat/backend-python-framework-draft`, phụ thuộc
PR #47; chưa triển khai production. Bộ dữ liệu Backend Python/Fresher riêng tư gồm
6 kỹ năng, 18 tiêu chí và đối chiếu 72 câu được chuẩn bị từ nghiên cứu cũ, không
commit ngân hàng/đáp án vào repository public và không tự điền theta.

Admin build tách output: `scripts/build-admin.ps1 -Target local` dùng
`config/development.json` → `admin_web/build/web-local`; `-Target production`
dùng `config/production.json` → `admin_web/build/web-production`. Preview local chỉ
đọc `web-local`, không fallback output cũ hoặc production. Các cấu hình thật đều
ignored; build không deploy hoặc thay backend/CORS. Xem [cách chạy](../admin_web/README.md).
Kiểm tra hai build thật PASS: hash output local và thư mục legacy không đổi sau
build production; localhost:8081 vẫn trả đúng bytes local. Hai regression preview,
Ruff check/format và PowerShell parser PASS. Không deploy lại production trong lượt này.

Admin Web đã tích hợp Kite: dùng
package gốc, shell, form, menu và bảng câu hỏi/khung desktop; giữ toàn bộ Auth,
phân quyền và hợp đồng backend IterPrep. Source nằm ngay trong `admin_web/`.
Xem [phạm vi, cách chạy và kiểm thử](admin-kite-integration.md).
Admin production đã cập nhật giao diện tại source `8174295` ngày 24/12/2026;
HTTPS index/JS khớp hash artifact. Bản trước `7155ae0` giữ nguyên để rollback.

Nhánh `feat/mobile-last-sign-in` bổ sung mốc đăng nhập riêng Mobile và cột/chi tiết
tài khoản Admin, phụ thuộc PR #45. Migration `20261224130000_mobile_login_activity.sql`
chỉ thêm receipt riêng và mở rộng projection đọc Admin; giữ dữ liệu cũ. Cloud đã áp
dụng migration này (26/26), xác minh 48 bảng cũ không đổi và giữ owner/ACL/search_path.
Backup database/roles mã hóa đã kiểm tra giải mã. Cần backend và bản Mobile mới
để bắt đầu ghi nhận; backend phát hành theo CI main và private image hiện có. Không
khôi phục lịch sử đăng nhập; thiếu mốc hiển thị “Chưa ghi nhận”, không suy là chưa
từng đăng nhập. Không cập nhật khi restore/refresh hoặc đăng nhập Admin; lỗi ghi
nhận không chặn Auth. Local: Mobile 629, Admin 241, native PostgreSQL 129 PASS;
kiểm thử dùng dữ liệu synthetic, không phải nghiệm thu đăng nhập Mobile live.

Mobile đang chuyển sang runtime production `https://api.tracnghiem247.click/v1`.
Launcher Android chọn rõ `config/production.json`, app thật `lib/main.dart` và
`/start`; file thật ignored, chỉ public Supabase/OAuth config. Các feature giữ
chung authenticated ApiClient, không fake override hoặc client-side scoring.
Cấu hình dev/evidence cũ giữ nguyên và có thể chọn rõ bằng `-ConfigPath`.
[VPS/backup rollout riêng](https://github.com/hung981vpp/iterprep/pull/42) đã kết nối
ba module Identity/Learning/Content; không suy readiness của Assessment/AI hoặc
nội dung đo từ health200. Xem [Mobile](../mobile/README.md). Nghiệm thu Pixel và
các giới hạn của lần chuyển production được cập nhật theo kết quả thực tế.
Pixel đã chạy app thật trên API HTTPS, khôi phục phiên Auth và nhận GET /v1/goals,
GET /v1/catalog/roles HTTP200 từ VPS; chưa lưu mục tiêu hoặc nghiệm thu vòng học thật.
Theo yêu cầu owner, chỉ hai file presentation login được trả về bố cục trước polish
PR #41, không đổi Auth logic. Full Mobile sau hoàn nguyên: 626 PASS/0 FAIL/0 SKIP;
analyze/format PASS. APK production không chứa entrypoint fixture, cùng signing
certificate với app đang cài và update -r giữ dữ liệu. Các module thiếu readiness
hoặc Cloud chưa có câu hỏi không được thay bằng fixture.
Onboarding được tinh gọn theo owner: bỏ “Mục tiêu học tập” và bộ đếm số bước,
giữ ba thanh tiến trình. Chỉ option pages trượt ngang; chữ mờ dần/trượt xuống
khi ẩn và hiện dần từ dưới lên. Ảnh minh họa cùng footer cố định. Reduced-motion
chuyển ngay; logic chọn/lưu mục tiêu và eligibility không đổi.
Trạng thái thiếu khung năng lực dùng minh họa vector cuốn sổ/kính lúp và thông báo
canh giữa, nút tải lại riêng; lỗi mạng vẫn được phân biệt. Không đổi publication guard.
Lỗi tải danh mục vị trí/công nghệ dùng cùng minh họa canh giữa, tiêu đề lỗi riêng;
bố cục compact/chữ lớn và retry trở về đầu danh sách. Full Mobile: 631 PASS;
không dùng danh mục trống thay cho lỗi tải và không thay đổi dữ liệu/backend.
Sau khi gộp PR #43 cùng tracking đăng nhập Mobile: full Mobile 634 PASS,
analyze và format PASS; giữ nguyên các chỉnh sửa login/onboarding đã chốt.


Kế hoạch hiện hành ở [Roadmap đồ án](current-development-plan.md).
M1 đã merge PR #35 tại `ad4430ec6ce922ec5cf8970c25899b3b05c17817`, main CI PASS.
M2 chức năng PASS trên Pixel với INITIAL GACAT sáu câu synthetic, restore giữa
phiên, hoàn thành và mở hồ sơ INSUFFICIENT đúng guard TEST/EXPLORATORY.
Không công bố theta hoặc kết luận MET/BELOW cho dữ liệu thử chưa hiệu chuẩn.

[Nghiệm thu M2](m2-development-acceptance.md) ghi lại launcher local, dữ liệu,
regression, bằng chứng và giới hạn. CI M2 đầy đủ lấy theo exact HEAD PR bàn giao.
Bốn evidence gốc M1 giữ nguyên SHA-256, dữ liệu nghiệm thu được bảo toàn.

M2 đã merge PR #36 tại `619f1dab2f072fa12e92eac6f424daaebe000d1f`, main CI PASS.
M3 chuẩn bị corpus Python/Fresher và provider acceptance nhỏ, offline 76 test PASS.
Owner chọn 9router cho Generation và Cloudflare Workers AI BGE-M3 cho Embedding.
Embedding live SINGLE/BATCH PASS đúng 2 call/3 vector 1024 chiều qua worker và
restricted native PostgreSQL. Usage UNKNOWN; Dashboard owner: 0,03/10.000 Neurons, billing chưa xác minh,
budget REVOKED, provider DRAFT. Generation/retrieval thật NOT_RUN; owner chốt `cx/gpt-5.6-luna`,
account pool và gateway nguyên bản, chấp nhận retry/output-cap limitations; còn chờ
quyền backend upstream và chi phí/quota trước Generation. PR #37 merge 827db68, main CI PASS, deployment SKIPPED.
Draft/permit/runtime nhận model ID @cf/vendor/model qua grammar giới hạn;
adapter, DNS/TLS, credential isolation và publication guards giữ nguyên.
Xem [cấu hình M3](m3-embedding-options.md) và [bàn giao M3](m3-ai-rag-acceptance.md).

PR #39 synthetic learning-loop acceptance đã merge tại `a379d1b`, main Checks
50450971431 PASS; evidence M1/M2/M3 giữ nguyên. UI mobile đang review riêng:
header Cupertino gọn cho sáu màn ưu tiên, card phẳng, disclosure cho provenance và
lịch sử; backend/API/logic đo không đổi. Local Mobile 615 PASS, analyze/format/Ruff
và Android debug build PASS. [Audit Pixel và handoff Gemini](mobile-ui-audit.md)
ghi rõ ảnh light/dark synthetic, phạm vi source/widget và phần chưa kiểm tra lại.
Generation/retrieval live vẫn NOT_RUN; không suy nghiệm thu live từ ảnh fixture.

PR #40 UI refresh đã merge tại `11e2eb1`, main Checks 50456835640 PASS.
Lượt polish tiếp theo dùng nhiệm vụ thật của active plan ở Home, các bước học,
biểu đồ mô tả ±1 SD, focus câu/feedback, trạng thái đánh giá lại gọn và login/onboarding.
Không thay backend, publication, palette, typography hoặc design system.
Xem [Mobile learning polish](mobile-learning-polish.md); ảnh Pixel dùng fixture
synthetic, không phải AI/Auth live hoặc dữ liệu đo năng lực thật.

Các mục theo phase bên dưới ghi lại snapshot của từng lần bàn giao; xem mục A6.1
cuối file cho trạng thái gate hiện tại, không suy live PASS từ fixture TEST.


## Phase 9B.0A-A1 provider transport - isolated implementation for review

Design PR #14 accepted at 728c7f3 and merged at 1eeb246; main Checks 48782539547 PASS
before A1 started. [A1 transport and acceptance](ai-provider-transport.md) adds strict
provider/security/budget refs, independent generation/embedding ports, Responses/Chat/
embedding adapters and the destination-bound Xingchi Responses profile. Bounded
HTTPCore numeric-IP connections verify actual peers and TLS hostname/SNI. No runtime
API/worker/RAG routing is changed; the existing adapter/graph/measurement engines remain.
Windows A1 fixtures: 127 PASS, including real loopback TLS. CI adds an isolated Linux
no-egress namespace for 11 real full-stack transport cases; actual regression/native/CI
results are linked from the separate Draft PR. All fixtures are SYNTHETIC_CONTRACT.
Live gateway/backend/auth/schema compatibility and semantic AI quality remain NOT_RUN.
A2-A6, executable migrations, Admin UI and provider activation are not implemented.

### A1 final-review follow-up to 4dc9566

[A1 F01-F04 contracts](ai-provider-transport.md#a1-securitycontract-review-follow-up-f01-f04)
cover explicit no-key-log certifi TLS contexts (including injected-context checks),
context-scoped suppression of raw HTTPCore trace records, float32 conversion for the
new embedding adapter and safe optional provider request IDs distinct from internal
correlation IDs. Windows A1: 186 PASS; 19 real namespace cases are exercised by CI.
Full regression/native/RLS results are recorded at the final PR #15 HEAD. Legacy vector
behavior and all Phase 4-9A assertions remain unchanged. A2/runtime integration, live
provider compatibility, Cloud/VPS/CD/R2 changes and PR merging remain outside scope.

## Phase 9B.0A provider management - design review only (11/12/2026)

[Audit and architecture proposal](phase9b0a-provider-management.md) cover independent
provider revisions, Responses/Chat adapters, encrypted masked credentials, capability
gates, immutable job bindings, SSRF controls, controlled derived-vector reindexing,
[database/API changes](phase9b0a-provider-database-api.md),
[security](phase9b0a-provider-security.md) and
[Admin/test plan](phase9b0a-provider-admin-tests.md).

Status: DESIGN ACCEPTED at 728c7f3; full management remains NOT IMPLEMENTED. The supplied Xingchi profile declares Responses; the latest operator instruction selects
gpt-6-luna as the sole generation-model candidate. Direct backend, strict-schema, auth and embeddings capabilities
are not verified. No live key/header value is copied to documentation. No source adapter,
UI, dependency, migration, Cloud/VPS or production configuration change is included.
Existing LangGraph, quota, RAG provenance and assessment algorithms remain unchanged.
Design follow-up to reviewed HEAD 28022f5 specifies standalone signed operator security/
budget registries and no-rebuild updates, circular-dependency-free bootstrap probes,
complete Admin read/impact contracts, separate retirement/replacement semantics,
verified vector reuse and independent A1-A6 implementation review milestones. Synthetic
contract evidence, live compatibility and semantic quality are distinct. All implementation
and live acceptance beyond the isolated A1 module remain NOT_IMPLEMENTED/NOT_RUN; later milestones require their own review.




## Public R2-managed client images (11/12/2026)

The 50 paths in assets/manifest.json (7,318,747 bytes) are managed by immutable public
R2 keys. The approved follow-up removes only their Git index entries; local files,
manifest hashes/paths, pubspec/UI/launcher/splash and R2 objects are preserved. Fonts
and platform metadata remain tracked. Inventory treats the manifest as authoritative
and rejects any tracked client image plus unknown untracked images. Exact-path ignore
rules prevent ordinary re-adds; force-adds fail CI. No Git history rewrite occurs.

Fresh-checkout CI uses download --require-missing before Flutter commands and verifies
all restored bytes. The all-assets jobs perform real public downloads on Windows/Linux;
normal download/inventory never needs credentials. See [asset setup](r2-assets.md) and
[exact 50-path list](asset-inventory.md). No backend/VPS/Supabase/CD change or R2 mutation.

Accepted PR #12 clean-source evidence: 50/50 public restores/hashes; mobile 66 tests,
admin 24 tests; analyze and Android APK/Mobile Web/Admin Web builds PASS at 39de325.
Android MaterialIcons warning remains recorded. iOS native build, device cold launch,
browser visual smoke and live OAuth/API integration remain untested for this migration.


## Staging CD preparation — disabled, proposed 11/12/2026

Adds fixed phase logs, a checksum-bound exact-push digest receipt, trusted upstream-run
verification, opt-in Tailscale OIDC/OpenSSH workflow, zero-argv restricted sudo capability
and a lock-protected highest-accepted release watermark. PR tests include isolated real
Compose automatic rollback after candidate replacement with synthetic registry/DB faults.
No repo opt-in variable, environment, secrets, tailnet/SSH/sudo/VPS/Supabase setting or
business backend change is made. Live automated CD remains NOT_RUN/OFF. The operator reports
PR #10 manual live rollouts/return-to-old successful; this is distinct from automatic fault
rollback. See [Continuous Deployment review guide](continuous-deployment.md).


## Manual runtime digest deployment — proposed, 11/12/2026

Review-only tooling under deploy/runtime adds private-digest pull, current image/config
snapshot, image-only Compose override, health/identity-learning-content read-only checks,
automatic verified rollback, durable interruption journal and exclusive runtime flock.
Isolated fault-injection tests and a test-only Linux CI job do not deploy or access Cloud.
No backend business/SDK/DB change, SSH/Tailscale setup or Phase 9B work. Real VPS deploy/
rollback remains NOT_RUN. See [runtime deployment](runtime-deployment.md).


## GHCR pre-created private package — proposed, 11/12/2026

The registry target becomes `ghcr.io/hung981vpp/iterprep-api-private`. Pre/post publication
checks require the existing named package with private visibility; 404 is always blocked.
A contents/packages-read-only preflight checks repository GITHUB_TOKEN metadata access on
same-repo PR/main/manual Checks, while fork PRs are excluded. Publication retains successful
same-repo main-push CI gating, exact checked SHA tags and GITHUB_TOKEN; no old public-package
fallback, backend business changes, VPS or Supabase action. Write access awaits approved
main publication; package grants are not modified by this change.


## Backend GHCR workflow — proposed, 11/12/2026

Separate `ci/backend-ghcr` review adds backend-only image build and secret-free container
smoke checks, existing SDK dependency constraints in Dockerfile, and SHA-tagged private
GHCR publication after successful same-repository main push Checks. Publication does not
repeat the test suite. Feature/PR builds cannot publish; no automatic deployment or
Supabase operation is added. Real registry publication awaits review/merge and successful
main CI. See [backend container publishing](backend-container-publishing.md).


## Phase 8 final review — 10/12/2026

PR [#6](https://github.com/hung981vpp/iterprep/pull/6) remains **DRAFT / unmerged** on
`feat/ai-agent-rag`. Focused fix `a917392` adds claim/execution preflight, exact pinned
policy/context/registry validation, policy retirement/finalization serialization, historical
read projection guards and atomic terminal handling of known duplicate candidates. Content
authoring shares the exact-stem fence; unrelated sink/audit/lease errors retain full rollback.
No Rasch/EAP, Bayes, GACAT, Muse or Assessment Service rewrite; no new runtime privileges.

[Verified source CI](https://github.com/hung981vpp/iterprep/actions/runs/48556005924):
**629 backend PASS**, including **57 native PostgreSQL**; **51 database/RLS PASS**;
Ruff, Mobile 66/Admin 24 and research smoke checks PASS. Local full backend: 572 PASS,
0 FAIL, 57 native SKIP. Repeated fake AI/RAG outputs match each other and the accepted
Phase-8 hash byte for byte. Historical evidence is preserved in separate directories.

Live OpenAI/R2 remain **NOT_RUN**. Production blockers include scheduled recovery/expiration
cleanup for locked/revoked owners and independent ingestion quota. Phase 9 draft consumption
must revalidate current evidence/context/source/provenance; AI DRAFT is not practice-ready
without appropriate semantic validation/review. No Cloud migration/deployment or Phase 9 work.
See [final-review handoff](phase8-final-review.md) and [lifecycle](ai-job-lifecycle.md).

## Hiện trạng mới nhất — Phase 8, 10/12/2026

PR #1–5 đã được nghiệm thu và merge theo quyền người dùng; PR #5 merge đúng accepted
HEAD d28a500 bằng merge commit bbdc7c3. Phase 8 nằm trên **feat/ai-agent-rag**, PR
[#6](https://github.com/hung981vpp/iterprep/pull/6) Draft, **chưa merge**. Một bounded
LangGraph workflow, OpenAI adapter, private R2 adapter, text/Markdown ingestion và pgvector
retrieval, evidence-gated context, queue/lease/quota và DRAFT generation đã hiện thực.
Không production model/config/calibration/approval/framework publication hoặc Cloud/VPS.
Live OpenAI/R2 và expert evaluation **NOT_RUN**; fake/synthetic test không chứng minh
chất lượng LLM thật. [Bàn giao hiện hành](phase8-handoff.md); các mục bên dưới là lịch sử.

## Đổi tên IterPrep — 09/12/2026

- Repository GitHub/remote đã là `hung981vpp/iterprep`; Flutter package `iterprep`,
  Admin `iterprep_admin`, backend service/distribution `iterprep-api`.
- Android/iOS dùng `click.hwungg.iterprep`, tên app **IterPrep**. Callback native mới
  đã được cho phép trên Cloud; Web vẫn dùng callback theo origin hiện có.
- Supabase Cloud đã đổi tên thành `iterprep`, giữ project ref/URL/database; tám
  migration local/remote vẫn khớp. Không đổi namespace ID dữ liệu hoặc khóa cache.
- Codegen/analyzer hai Flutter app qua; 45 test mobile, 18 test Admin, 116 test
  backend và 44 test SQL qua. Compose config hợp lệ; backend live `/health` trả
  service `iterprep-api`. Đã ký/cài/chạy iOS debug với ID mới; metadata đọc từ
  iPhone xác nhận **IterPrep** / `click.hwungg.iterprep`. Người dùng đã đăng nhập
  Google và xác nhận vào trang chủ trên app ID mới. Android mới chưa kiểm tra.

## Snapshot ngày 09/12/2026 (lịch sử)

Ngày 09/12/2026: đã thêm onboarding 3 bước (vị trí → Intern/Fresher → công nghệ),
chỉ dùng Be Vietnam Pro, bỏ font Lora khỏi hai app. Header/footer của onboarding
cố định, chỉ vùng lựa chọn cuộn; không có logo/Để sau. Sau đăng nhập hoặc khôi
phục phiên, kiểm tra mục tiêu server để chọn onboarding/trang chủ; lỗi tải có
retry. Lưu qua repository đã có và chỉ nhận framework đã công bố. 54 test mobile
và 18 test Admin qua; có kiểm tra scroll cố định, dark/landscape/chữ lớn, back,
lỗi lưu, chặn ghi lặp, khung trống và giữ cache cũ. Dữ liệu lưu trong widget test
là fixture; chưa xác minh lưu mục tiêu qua API từ iPhone với khung Cloud thật.

| Phần | Trạng thái |
| --- | --- |
| Flutter mobile | Khởi chạy, 5 tab giữ trạng thái, trang con, xử lý route không tồn tại |
| Thanh tab Liquid Glass | Pill kính standard, theme ấm sáng/tối, fallback nhãn xuống dòng cho chữ lớn. 44 test mobile qua; bản tab trước đã debug/release trên iPhone và người dùng xác nhận mượt; chưa đo FPS/profile |
| Màn mở đầu | Nền đất nung tràn màn hình, chỉ logo kem ở giữa; đợi ảnh vẽ xong rồi phóng to/thu nhỏ trong 1100 ms, preload màn đích rồi fade intro 800 ms. Giữ deep link, retry và Reduce Motion; 7 test startup qua, đã ghi được logo lớn và fade trên iPhone qua hot restart |
| Android debug | Đã cài/chạy `click.hwungg.iterprep` trên Android Emulator Pixel 5/API 33 Google Play/x64 qua WHPX; xem onboarding, chụp được slide Tiếp/Trước giữa chuyển cảnh, hot reload 402 ms. SDK/JDK/AVD/cache ở E:\DATN. Chưa thử OAuth/lưu mục tiêu hoặc đo profile trên máy này; BlueStacks Android 9 đã thử ở bản trước |
| Mục tiêu nghề nghiệp | API khung PUBLISHED, chọn/lưu theo user, một mục tiêu hiện tại, lịch sử và idempotency; Flutter đã nối adapter và kiểm thử UI. Cloud chưa có khung công bố; chưa thử API trên iPhone |
| Sáng/tối | Mobile, lưu tùy chọn trên thiết bị |
| M05 chuẩn bị đánh giá | Trạng thái chưa kết nối; không mở phiên |
| M07/M13 hồ sơ và lịch sử | Tài khoản đọc/sửa tên DB và lịch sử mục tiêu đã có; hồ sơ năng lực/lịch sử đánh giá vẫn trống |
| M01–02 Auth mobile | Google/GitHub OAuth, callback, theo dõi phiên và đăng xuất đã có code; đã thấy callback đăng nhập thật và khôi phục phiên sau hot restart trên iPhone; chưa kiểm thử riêng từng provider và đăng xuất thật |
| Google native iOS | Đã build/ký/cài/chạy qua xcross; người dùng hoàn tất native Google và app hiện tài khoản. Hot restart 4.0 giây vẫn vào home, khôi phục phiên Supabase. Hủy/retry/logout có test; chưa thử các trường hợp này trên máy thật |
| Google native Android | Đã bật adapter Android, dùng Web audience và Android OAuth client khớp package/SHA-1 APK debug. 18 test auth và analyzer qua; Pixel 5/API 33 hiện hộp thoại native và người dùng xác nhận vào màn chọn vị trí/trang chủ. Backend debug nối qua adb reverse. Chưa thử cold launch/logout, release signing hoặc Android vật lý |
| Màn chào mừng | Giao diện theo ảnh tham chiếu: minh họa offline, nền kem, hai nút pill; có sáng/tối, cuộn cho màn thấp/chữ lớn; đã xem trên iPhone thật |
| M06/M08–12 | Chưa có nghiệp vụ đánh giá, luyện tập hoặc AI |
| Web quản trị | Supabase PKCE Google/GitHub, gate quyền từ DB và 3 màn Content có biểu mẫu; 18 test và Web release qua. Chưa xác minh đăng nhập/token/mutation thật trong browser |
| FastAPI | Auth/JWKS, me/catalog/goals và 16 thao tác Content authoring; ba login/pool riêng, TLS verify-full. Hai client có adapter; chưa deploy VPS |
| Supabase/research | 33 bảng, pgvector 0.8.2, RLS/index/7 capability role, ba login API riêng. 44 test SQL qua; 8 migration khớp Cloud. Approval/revision và taxonomy đã công bố được bảo vệ; chưa thuật toán |
| Lưu trữ file | Đã chọn Cloudflare R2; Supabase Cloud giữ Auth/DB. Chưa tạo bucket hoặc tích hợp R2 |
| Deploy | Compose local và Caddy mẫu; chưa triển khai hoặc xác minh Docker runtime |
| CI | File workflow; chưa chạy trên GitHub |
| Thư viện API/Auth/model | Mobile Auth có adapter Supabase và secure storage/PKCE; đã khôi phục phiên sau hot restart trên iPhone; Web dùng browser storage; chưa kiểm thử cold launch/Android |
| Tổ chức mã nguồn | Flutter chia feature; career tách domain/data/presentation, route từng feature, widget dùng chung tách file; Operations backend tách router/schema/service |

## Kiểm tra local ngày 08/12/2026

- Mobile: `flutter analyze` sạch; 44 test qua: 16 widget test và 28 test repository/controller/adapter.
  Bao gồm đọc cache cũ, dữ liệu lỗi, lưu/đọc lại, lỗi lưu và phục hồi, chặn lưu lặp,
  các route, màn hình hẹp/ngang/tablet, theme tối và chữ lớn.
  Auth kiểm tra cả hai provider với SDK, PKCE URL, callback đúng/sai, phiên hết hạn,
  lỗi callback trong lúc mở trình duyệt, retry/chặn lặp, hiển thị tài khoản/đăng xuất
  và adapter secure storage qua platform channel giả.
  API mới có test bearer mới nhất, refresh session hết hạn, loại response sau logout,
  xóa mục tiêu trong bộ nhớ khi đổi tài khoản, pagination, retry cùng key và receipt cũ.
  Widget test dùng Dio adapter: khung trống không cho lưu, chọn/lưu/history theo API,
  sửa tên/chặn gửi lặp và giữ nguyên `goal.v1`. Không dùng fixture cho dữ liệu Cloud.
- Admin (09/12/2026): `flutter analyze` sạch; 18 test qua (11 widget, 7 SDK/adapter),
  Web release build thành công. Google/GitHub PKCE, refresh/logout SDK qua mock HTTP;
  bearer/pagination/idempotency và late response qua Dio fixture. Widget test có
  role/403/đăng xuất, nhập danh mục, tạo khung/explicit targets, publish/retire, revision
  conflict giữ draft, loading/error/empty/retry, chặn gửi lặp, validation. Danh sách
  và form qua desktop/hẹp/ngang với chữ lớn. Backend/CORS 8081 qua HTTP local;
  OAuth Cloud authorize trả 302 tới GitHub, chưa xác nhận callback allowlist hoặc
  account thật. Kênh điều khiển browser không khả dụng; chưa xem UI bằng browser thật.
  Config ignored đã có public key/URL. Theo email người dùng xác nhận đã cấp
  admin+expert, giữ learner và audit hai grant; runtime Cloud đọc profile/Content
  trả 200 qua Principal override. Chưa xác nhận thao tác Content từ browser thật.
  Người dùng đã gửi ảnh access gate; browser gọi `/me` trả 503 vì backend sandbox
  không tải được JWKS (WinError 10013). Đã mở lại process có mạng, live probe tải
  JWKS và từ chối chữ ký giả 401. Ảnh tiếp theo đã hiện thiếu grant và được xử lý
  bằng việc cấp role đúng email ở trên.
  Tải trang: đã chuyển preview local sang release content-hash/gzip/engine local
  tại 8081; index/bootstrap/CanvasKit revalidate, JS hash immutable. HTTP JS 857 KB
  khoảng 197 ms, CanvasKit 2,08 MB khoảng 536 ms, cached JS 304; chưa đo browser
  first-frame. API local dùng IPv4, Web giữ origin/callback localhost:8081.
- Hai app đã build Web release trước lần sửa UI chào mừng; mobile mới tiếp tục qua
  analyzer, 32 test và build iOS debug cho giao diện mới; fade mới đã cập nhật qua hot reload/restart.
- iOS: xcross 2.1.3 build Dart, SwiftPM plugins và runner thành công, ký/cài/chạy trên
  iPhone iOS 27. Debugger attach và hot reload (`r`) đã qua. Bundle ID
  `site.tracnghiem247.tracnghiem247`; artifact tại `mobile/build/xcross-ios/tracnghiem247.app`.
  Đã chụp UI thực tế tại `tmp/iphone-welcome.png` (ignored). Bản cài giữ URL scheme
  `vn.tracnghiem247.app` và `FlutterDeepLinkingEnabled=false`.
- Backend: Ruff check/format sạch; 116 test qua, gồm JWT ES256/RS256, claims/rotation,
  account LOCKED/thiếu hồ sơ, thu hồi role và DB outage; từ chối login DB có quyền cao
  hoặc TLS không xác minh. Dedicated pool đã đọc Cloud thật, context/role reset sau
  commit/rollback; HTTP `/v1/me` + Cloud repository trả 200 qua override danh tính đã
  xác minh. Chưa có request bằng access token thật từ mobile. Có một cảnh báo deprecation từ
  Starlette/httpx trong dependency kiểm thử, không làm thất bại test.
  Bao gồm 14 test SQL repository thật qua PGlite/PostgreSQL: chỉ khung công bố,
  phân trang, replay/conflict, chuyển mục tiêu, owner, rollback và khóa tài khoản.
  Pool Learning Cloud đã qua smoke reset sau rollback; me/catalog/goals trả 200
  qua override Principal, từ chối framework không tồn tại 404. Đây chưa phải test
  concurrency nhiều connection hoặc request bằng access token từ thiết bị.
  Content có kiểm thử admin không được công bố, grant expert bị thu hồi, bản nháp,
  revision cũ, clone/idempotency, approval, taxonomy bất biến và rollback audit.
  Preflight/smoke rollback Content trên Cloud qua; login Content/TLS/pool đã thử với
  learner thật nhận 403, HTTP qua Principal override. Không cấp role cho tài khoản thật.
- Database: 18 test PGlite/PostgreSQL qua với Auth stub. Người dùng báo migration chạy
  thành công trong SQL Editor Cloud; probe Data API xác nhận `profiles` chặn đọc ẩn
  danh (HTTP 401, PostgreSQL 42501). Kết quả verification SQL người dùng gửi xác nhận
  đủ 4 bảng bật RLS, 5 vị trí active, hai bộ đếm thiếu profile/grant bằng 0 và 5 cờ
  quyền cần chặn đều false. Agent đã chạy lại verification Cloud qua CLI với kết quả
  khớp, so sánh nguồn/security mode/search_path của function và hai trigger.
  History `20261208091409` local/remote khớp, dry-run báo database up to date.
  Security advisors còn một WARN leaked-password protection; không có lỗi bảng/RLS.
  Smoke rollback Cloud đã xác minh tạo Auth/profile/grant, cập nhật tên qua backend,
  RLS theo owner và hồ sơ LOCKED; không lưu dữ liệu thử hoặc quyền SET ROLE tạm.
  Dedicated login Identity đã provision vào `.env` ignored và API đã nối DB.
- Schema đầy đủ: migration đã áp dụng Cloud (33 bảng, 32 private). 44 test
  PGlite/pgvector qua, bao gồm assessment/learning/AI chạy bằng role RLS. Preflight
  transaction rollback Cloud đã qua; verification sau apply xác nhận mọi bảng RLS,
  không thiếu FK index, không có client callable private function hoặc sai quyền ghi result.
  Policy SELECT chồng lặp đã gộp; advisors chỉ còn WARN leaked-password protection
  ngoài luồng OAuth hiện dùng. History tám migration local/remote khớp; Identity,
  Learning và Content đã provision login, DSN chỉ lưu trong `.env` ignored. Cloud
  vẫn 0 công nghệ/kỹ năng/khung; không lưu fixture. Xem `database.md` và `content-api.md`.
- Cấu trúc: kiểm tra import và ranh giới source không phát hiện domain phụ thuộc
  UI/IO hoặc presentation gọi Dio/Supabase/SharedPreferences trực tiếp.
- Cấu hình: JSON và metadata Android/iOS hợp lệ; `docker compose config --quiet` qua.
- Android: đã tạo/cài/mở APK debug trên BlueStacks 5, xác nhận đúng activity và
  xem màn hình thực tế; hot reload qua trong 313 ms. Xem `android-debug.md`.

Đã đọc được cấu hình Auth công khai từ Supabase Cloud: Google/GitHub đã bật.
Khởi tạo OAuth PKCE cho redirect mobile/Web trả HTTP 302 đến đúng nhà cung cấp.
Lần thử đầu trên iPhone về `localhost`. Sau khi người dùng thêm chính xác callback
mobile vào Redirect URLs của Supabase, OAuth đã quay về app và hiển thị tài khoản
thật. Đã chụp UI sau callback và sau hot restart: phiên đăng nhập được khôi phục.
Chưa kiểm thử riêng từng provider trên máy thật, đăng xuất thật, cold launch sau kill,
OAuth Android, thiết bị Android vật lý, trình đọc màn hình, Docker runtime hoặc CI trên GitHub.

## Các bước tiếp theo

1. Hoàn tất ma trận Auth: từng provider, đăng xuất, cold launch và Android theo `docs/auth-setup.md`.
   Backend đã có xác thực bearer; migration nền Identity/Content đã chuẩn bị và kiểm thử
   cục bộ, đã xác minh Cloud/history. Login/adapter Identity DB đã hoạt động, kiểm tra
   trạng thái/quyền hiện hành. Flutter đã có adapter API; cần địa chỉ API HTTPS dùng
   được từ thiết bị rồi thử token mobile thật.
2. Thử callback/đăng nhập và luồng Content thật từ Admin Web; Auth/API và form đã có.
   Tài khoản quản trị cần grant DB rõ ràng. Chuẩn bị/công bố khung có chuyên gia duyệt
   rồi hoàn thiện assessment readiness; Cloud đang trống khung.
3. Hiện thực Rasch/EAP, phiên đánh giá, ghi lượt chống lặp, khôi phục/hủy và công bố kết quả.
4. Hiện thực chẩn đoán/GACAT, điều kiện đủ bằng chứng và cấu hình có phiên bản.
5. Nối Learning/RAG/Agent, kiểm duyệt, lộ trình xác nhận và đánh giá lại độc lập.
6. Hoàn thiện nghiệp vụ Web quản trị theo quyền, kiểm thử tích hợp và thiết bị thật.
7. Thực nghiệm, triển khai, kiểm tra tải và báo cáo với bằng chứng thu được.

Các bước này là lộ trình, chưa phải công việc đã hoàn thành hoặc số liệu đã kiểm định.

## Vị trí onboarding từ database — 10/12/2026

Đã nối bước chọn vị trí với API roles có sẵn, không thay schema/grants hay tạo
dữ liệu mẫu Cloud. Dùng role ID để lọc khung, bỏ enum vị trí cố định, có
loading/error/empty/retry và tải lại danh mục mỗi lần mở onboarding. Full suite
62 test qua trước chỉnh lifecycle; thêm test mở lại màn và 25 test career qua.
Đã thấy Android gọi `/v1/catalog/roles` trả 200 và hiển thị 5 vị trí DB; ảnh
ignored `tmp/iterprep-database-roles.png`. Backend/Intern chưa có khung công bố,
app báo trống và không cho lưu; không tạo mục tiêu thật trong lượt xác minh.
Backend debug đang chạy; launcher Android tự reverse cổng API khi URL là localhost.

## Danh mục onboarding — 10/12/2026

Theo yêu cầu bổ sung đủ vị trí, đã nạp thật 10 công nghệ, 42 kỹ năng và 20 khung
DRAFT lên Supabase qua login Content/RLS hiện có. Mỗi vị trí có hai hướng, mỗi
hướng có INTERN và FRESHER. Không thêm vị trí hoặc thay đổi quyền, Auth, mục tiêu
người học. Manifest và hướng dẫn ở [onboarding-catalog.md](onboarding-catalog.md).

Chạy thử rollback xác nhận cả bốn bộ đếm công nghệ/kỹ năng/khung/audit vẫn 0.
Apply tạo 72 audit; chạy lại tạo 0 dòng mới, giữ nguyên 20 họ khung. Readback qua
Content repository thật có 4 nháp/vị trí; Learning thấy 10 công nghệ và 0 khung
công bố. Publication-check trả empty_framework đúng dự kiến: kỹ năng mới là đề
xuất trong manifest/audit, chưa gán weight/target_theta hoặc ghi nhận duyệt.
Mobile vẫn chưa hiện lựa chọn công nghệ cho đến khi chuyên gia hoàn thiện và công bố.
Script import qua Ruff; không thay mã runtime hoặc schema ở bước bổ sung này.

## Hoàn thiện lưu và khôi phục mục tiêu — 10/12/2026

Mobile chỉ báo lưu thành công sau khi đọc lại được mục tiêu hiện tại từ API.
Nếu POST đã trả lời nhưng GET chưa xác nhận có mục tiêu thì giữ màn chọn và mã
idempotency để thử lại. Danh mục khung autoDispose, tải lại khi quay vào màn chọn.
Thêm kiểm thử API adapter mô phỏng transaction đã commit nhưng mất phản hồi, retry
cùng key không tạo trùng và khởi động app với container/repository mới đọc mục tiêu
từ server. Đây là fixture kiểm thử, không phải xác minh lưu thật trên thiết bị.

Người quản trị yêu cầu dữ liệu thật, không dùng trọng số/ngưỡng giả định. Đã dừng
công bố và xác minh Cloud vẫn 20 DRAFT, 0 khung công bố, 0 target kỹ năng và 0 mục
tiêu người học. Gỡ bộ số tạm và script công bố. Luồng thật còn chờ bộ tiêu chí đã
thẩm định; không thay giả định kỹ thuật bằng ghi chú để vượt điều kiện công bố.

## Question Bank Research v0.3 — 10/12/2026

Đã hiện thực cục bộ module `backend/app/questions`, importer riêng tư và Questions/Reviews
trong Admin Web. Có tìm kiếm/lọc/phân trang, soạn nháp, phiên bản/family, nguồn URL/chunk,
gửi duyệt, quyết định của expert, retirement, revision, receipt/idempotency và audit.
Admin không có expert không được phê duyệt. Nội dung đã duyệt không được ghi đè;
learner không có endpoint truy cập đáp án. Tham số hiện có chỉ đọc, không tạo IRT.

Migration mới `20261210032224_question_bank_authoring.sql` **chỉ tồn tại cục bộ**,
chưa áp dụng Supabase Cloud. Hai bảng batch/item giữ provenance AI được biên soạn
bên ngoài mà không giả `ai_run`; các câu này bắt buộc RESEARCH và không được dùng
trong đánh giá chính thức, kể cả có parameter. Xem [API/importer](question-bank-api.md)
về thay đổi PK của nguồn và tương thích dữ liệu cũ. API mới cần migration trước khi dùng.

Đối chiếu 21 kỹ năng nghiên cứu với danh mục 42 kỹ năng hiện có bằng mapping phiên bản/hash;
không thêm taxonomy hay ghi đè danh mục. Các ánh xạ PARTIAL, gồm HTML/CSS cùng mã
`html_css`, được giải thích trong [bảng ánh xạ](research-skill-mapping.md). Không nhập
trọng số/ngưỡng nghiên cứu vào framework vận hành, không công bố 20 framework DRAFT.

Gói đáp án v0.3 nằm trong `output/research/` ignored. 48 object đầu bằng sâu JSON
v0.2.1 do người dùng cung cấp; thêm 24 câu thuộc 24 họ mới, tổng 72 câu / 48 họ.
Mỗi kỹ năng có 12 câu / 8 mã họ. JSON/CSV khớp, toàn bộ UNREVIEWED, AI_AUTHORED_CANDIDATE,
IRT null. Có QA theo item, 40 kiểm tra hành vi chạy thực tế và 32 item kiểm tra bằng
tài liệu; chưa phải thẩm định chuyên gia hoặc bằng chứng đo lường. Có ba lưu ý
wording/construct ở báo cáo riêng tư; giữ nguyên baseline theo yêu cầu.

Kết quả kiểm tra thực tế cuối giai đoạn:

- Backend: **149 passed** (unit, integration PostgreSQL/PGlite, security/API contract);
  còn một cảnh báo deprecation Starlette/httpx trong công cụ test. Ruff sạch.
- Database: **45 passed** trên PostgreSQL/PGlite + pgvector dùng một lần, không Cloud.
- Admin: **24 passed**, analyzer sạch, build Web release thành công; có widget test
  filter/phân trang, biên soạn, review/RBAC và bố cục hẹp với text scale 2x.
- Importer: mặc định kiểm tra file không mở DB; transaction preview cho chính 72 câu
  thực thi thành công rồi rollback. Test rollback khi audit lỗi, import lặp, tái sử
  dụng 48 câu không đổi và cấm review giả/parameter tự sinh đã qua.

[Pilot study](pilot-study-design.md) mới là thiết kế: tách TEST/SIMULATION/PILOT/OFFICIAL,
consent, exposure và response riêng, chỉ dùng câu đã duyệt, không đòi IRT ban đầu,
không kết luận đạt/không đạt. Chưa tạo pilot API, người tham gia hoặc lượt trả lời.

Chưa làm trong giai đoạn này: triển khai migration/API mới lên Cloud/VPS, import
thật, expert review, hiệu chuẩn Rasch, framework đủ điều kiện công bố, pilot thực tế,
đo tải nhiều connection và xác minh luồng Questions/Reviews bằng trình duyệt đăng nhập
thật. Mobile không đổi; không lấy build Web làm bằng chứng Android/iOS. Không commit/push
hoặc công bố gói có đáp án. Bước tiếp theo cần người vận hành xem migration, chuyên gia
thẩm định nội dung và chốt protocol pilot; không tự vượt các điều kiện này.

## Hoàn tất importer Muse v0.3.2 — 10/12/2026

Muse v0.3.2 là ngân hàng ứng viên chính do người vận hành chọn, thay vai trò của gói
Codex v0.3. Không dùng 24 câu Codex làm ngân hàng chính hoặc tự gộp chúng vào Muse.
`research/question-bank-selection.json` lưu lựa chọn và hash, không chứa đáp án.

Importer nhận 72 câu / 48 họ, bảo toàn JSON nguồn/provenance/external ID. Có 59 item
content_version 0.3.2 + revision_history; 13 item thiếu hai trường, không tự điền lịch sử.
Migration mới `20261210044136_question_import_source_payload.sql` chỉ ở local, thêm
source_payload JSONB vào receipt append-only/RLS. Receipt cũ giữ NULL, không backfill
hoặc suy đoán lịch sử; test tương thích/replay đã qua. Trường code_snippet riêng được
bảo toàn; repo_skill_id đối chiếu taxonomy cũ, không tạo danh mục mới.

Bằng chứng kiểm thử thực tế trong giai đoạn này:

- **167 test backend qua**, Ruff sạch. Bao gồm schema Muse, missing/null/empty history,
  source snapshot bất biến, rollback, replay, namespace riêng, migration dữ liệu cũ,
  dry-run không mở DB và chặn libpq routing override ra ngoài loopback.
- **45 test database qua** trên PostgreSQL/PGlite + pgvector; schema/RLS không hồi quy.
- **12/12 câu SQL, 29 assertion qua** bằng PostgreSQL 19.0 / PGlite 0.6.2 local.
  Đối chiếu JSON được bàn giao; không dùng SQLite làm bằng chứng PostgreSQL.
- Chính ngân hàng Muse đã qua file dry-run, preview rollback, lỗi audit rollback,
  commit local tạm 72 câu và replay 72/72 không tạo trùng. Readback snapshot và projection
  khớp dữ liệu gốc, metadata hiện diện/thiếu đúng 59/13; không tạo review/IRT/framework.
- DB PGlite dùng một lần đã đóng sau test; Docker daemon không sẵn, chưa kiểm chứng
  server PostgreSQL native qua TCP/psycopg hoặc persistence sau khởi động lại.
  Mobile/Admin không sửa trong lần tiếp nhận này; không lấy các test cũ làm test mới.

Còn một cảnh báo deprecation Starlette/httpx trong test, không gây thất bại. Chưa áp
migration/import Cloud, không tự duyệt/hiệu chuẩn/công bố framework, không commit/push.
Chưa chuyển sang Rasch/EAP Engine. Chi tiết tại [tiếp nhận Muse v0.3.2](question-bank-muse-v032.md).
Ngân hàng/source ZIP/báo cáo có đáp án nằm ở output ignored, không nằm trong Git public.

## Phase 4 — Rasch 1PL / Grid EAP, 10/12/2026

Đã tổng quát hóa importer: schema_version độc lập package_version, legacy adapter rõ
ràng, count/family theo payload, coverage tùy bank, projection công nghệ vận hành,
chặn nguồn bị loại cả khi đổi package/reformat/thêm metadata. Muse giữ nguyên byte
JSON, namespace/hash/provenance và tỷ lệ metadata 59/13; import local rollback/replay qua.
Không tạo thêm câu hoặc b, không thay đổi Cloud.

Đã hiện thực lõi assessment số học Rasch/Fisher, grid/prior log-space, EAP/variance/SD,
Expected Fisher Information, immutable posterior/multi-skill và serialization/config
compatibility. Kỹ năng chưa có đáp án trả UNMEASURED và EAP/SD None, không phải năng lực 0.
Không scoring API/session/idempotency mới; caller nghiệp vụ vẫn phải xác minh nguồn b.

Baseline backend 167 PASS; sau giai đoạn **253 PASS, 0 FAIL, 0 SKIP**, gồm 17 regression
manifest và 69 test numeric/golden/research. Ruff check/format sạch từ cwd backend
như CI; còn một cảnh báo deprecation Starlette/httpx trong test. Database **45 PASS**;
Admin **24 PASS** và analyzer sạch; mobile **66 PASS** và analyzer sạch sau format fixture.

Tám golden case đối chiếu quad độc lập, dung sai abs 5e-6, max observed khoảng
2.5251e-6. Stress gần biên có sai số lớn hơn: không có bảo đảm độ chính xác chung cho
grid mặc định. 45 sensitivity comparisons tách discretization khỏi truncation. Hai
run seed 247 / 500 learner mô phỏng / 2 skill / 24 item/skill cho kết quả bằng byte;
RMSE 0.4684358282, MAE 0.3683182389, Bias -0.0236196060, không phải hiệu chuẩn/participant data.

Quy trình Git/review đã thêm AGENTS.md; Question Bank/Importer ở PR #1 riêng, engine ở
feat/rasch-eap-engine phụ thuộc PR đó. Không merge main, force push, viết lại lịch sử
hoặc công bố ngân hàng đáp án. Xem [engine](psychometric-engine.md) và [bàn giao](phase4-handoff.md)
cho file/commit/PR, kết quả và giới hạn.

Chưa làm: Assessment Service/Session API chính thức, Pilot API, mobile assessment,
IRT calibration thật, Bayes/GACAT, Agent/RAG/Learning/reassessment, framework publication,
Cloud migration/import hoặc VPS deployment. Dừng ở bàn giao để review.

## Phase 4 final review fixes — 10/12/2026

Sửa hash deterministic simulation: ghi UTF-8/LF bytes, hash chính file readback. Giữ
30 file bằng chứng cũ không đổi; hai run mới seed 247 / 500 learner tổng hợp / 2 skill /
24 item/skill khớp hash file/manifest và parsed dữ liệu cũ (max delta EAP/SD=0).

Replay importer kiểm tra contract vận hành đã lưu, đổi projection/provenance/lineage
hoặc mapping trả 409 import_operational_conflict; metadata mô tả và legacy/modern
tương đương vẫn replay. Không thay Muse, không schema/migration mới.

Full backend 265 PASS / 0 FAIL / 0 SKIP, database/RLS 45 PASS, Ruff check/format sạch;
còn một cảnh báo test dependency. [Final-review evidence](phase4-final-review.md).
[Boundary policy](posterior-boundary-policy.md) chỉ là đặc tả cho Service tương lai,
không ngưỡng chính thức hoặc thay grid âm thầm. Không triển khai Assessment Service,
apply Cloud, publish hoặc merge PR trong nhiệm vụ sửa lỗi này.


## Phase 5 — Assessment Service, 10/12/2026

Đã merge PR #1 và #2 theo đúng HEAD được nghiệm thu, dùng merge commit và không xóa
branch. PR #2 retarget main, diff không đổi, merge tree khớp approved HEAD; CI mới
trên base đó thành công trước khi merge. Không có deployment workflow được kích hoạt.
Main local đã đồng bộ; nhánh triển khai là feat/assessment-service, review tại
[PR #3](https://github.com/hung981vpp/iterprep/pull/3), không tự merge PR này.

Đã hiện thực readiness, INITIAL/start/restore/current/next/answer/pause/resume/cancel/
finish/result, tái sử dụng nguyên engine Rasch/EAP. Snapshot đóng băng cấu hình đo,
framework/goal, target/skills, question/parameter và policy; restore từ chối mismatch.
Hard eligibility chặn RESEARCH/unreviewed/retired/sai scale-kind/AI chưa calibrated,
loại family đã expose và kiểm tra coverage; không hạ điều kiện để mở phiên.
Baseline ROUND_ROBIN_UUID_V1 không phải GACAT; exposure ghi ngay khi issuance.

Answer dùng restricted tn_assessment, owner/exposure/session/item locks, canonical
body hash và receipt/audit trong cùng transaction. Replays không tăng posterior lần
hai; conflict body trả 409; failure rollback. Boundary diagnostics theo từng skill,
không đổi grid/prior. COMPLETED khác đủ điều kiện công bố: TEST, EXPLORATORY/PROVISIONAL,
warning, thiếu count/SD hoặc bằng chứng bị rút đều không có theta/kết luận chính thức.
Learner DTO không trả đáp án, giải thích, b, posterior, pool hoặc trace nội bộ.

Migration 20261210064940 chỉ thêm dedicated NOLOGIN capability và exposure-owner
trigger lock cho assessment/practice; không thêm bảng/cột, không seed config/bank,
không apply Cloud. Không thêm dependency production. [Kiến trúc và rollback](assessment-service.md),
[11 endpoint và lỗi](assessment-api.md), [file/commit/bằng chứng](phase5-handoff.md).

Baseline Phase 4: **265 backend PASS**. Local Phase 5: **312 PASS, 0 FAIL, 4 SKIP**
(native PostgreSQL không cấu hình local), một warning Starlette/httpx đã có từ trước;
**45 database PASS**, Ruff check và format check sạch (cả research/scripts theo CI).
CI source cuối e2820bf chạy PostgreSQL 17 thật: **316 PASS, 0 FAIL, 0 SKIP**,
gồm cả bốn test native. [PR Checks](https://github.com/hung981vpp/iterprep/actions/runs/48494791302)
và push Checks đều thành công; database, Mobile và Admin Web đều PASS. Supabase
Preview SKIPPED, không deployment. Không suy concurrency từ PGlite.

Chưa có config/boundary policy production được thẩm định hoặc bank đủ điều kiện để
mở phiên thật. 72 Muse vẫn nguyên RESEARCH/UNREVIEWED/IRT null. Chưa xác minh managed
Supabase Auth/TLS/runtime pool/deployment, native PostgreSQL local hoặc tải nhiều
người dùng; concurrency CI chỉ chứng minh các race đã test, chưa phải load test.
Mobile/Admin source không đổi; CI vẫn chạy analyzer/tests hai client. Chưa mobile
assessment UI, REASSESS đầy đủ, Bayes/GACAT, Agent/RAG/Learning/Pilot/calibration thật.
Dừng tại PR #3 để review, không triển khai giai đoạn tiếp theo.


## Phase 5 final review fixes — 10/12/2026

Bổ sung versioned framework_scale_links trong frozen assessment config settings,
pin target_scale_link trong session snapshot. Publication config mới kiểm tra exact
framework-version/scale; DB chặn MET/BELOW mới thiếu pin tương thích. Không gán scale
cho 20 framework DRAFT, không backfill hoặc chuyển đổi target/theta lịch sử. Framework
publication độc lập với measurement readiness; config cần expert attestation riêng.

Evidence shared/exclusive transaction fence serialize assessment với q/parameter
withdrawal. Question write commands và importer lấy exclusive fence trước pre-locks;
statement triggers bao phủ UPDATE/DELETE/review revocation/activation. Hiệu lực theo
commit, không theo retired_at hoặc thời điểm request. Kết quả/receipt đã công bố giữ
nguyên khi withdrawal tới sau. Không mở UPDATE privilege cho tn_assessment.

GET dùng production ModuleDatabase.transaction với REPEATABLE READ READ ONLY từ
trước identity query, đảm bảo status/count/item/results cùng snapshot. Engine Phase 4
không đổi; service đòi đủ bảy field EAP ở start/restore, đối chiếu exact frozen config
và fingerprint. Không ngầm dùng default hoặc đổi version của phiên đang chạy.

Local full sau sửa: **344 PASS / 0 FAIL / 18 native SKIP**, 124.56s; một warning
Starlette/httpx đã có. Dùng -p no:cacheprovider vì local pytest cache gặp lỗi ACL/path,
không skip test hay thay assertion. Database/RLS **47 PASS / 0 FAIL / 0 SKIP**, Ruff
check/format sạch. Native CI PostgreSQL 17 ở fab2a7f: **362 PASS / 0 FAIL / 0 SKIP**,
gồm **18 native tests PASS**. [Source CI](https://github.com/hung981vpp/iterprep/actions/runs/48499553236)
đã thành công, database và hai Flutter jobs đều PASS; Supabase Preview SKIPPED.
[Bàn giao final review](phase5-final-review.md) lưu kết quả và phạm vi kiểm chứng.

Fixture positive path cô lập đi đúng nhánh OPERATIONAL/CALIBRATED với mọi dữ liệu
SYNTHETIC TEST ONLY, kiểm tra MET/BELOW thật trong test và từng blocker độc lập.
Không cài fixture/config/target/calibration này vào production. Migration chỉ local/
disposable CI; chưa Cloud/VPS, không sửa Muse, không merge PR #3 hoặc bắt đầu GACAT.


## Phase 6 — Bayesian Knowledge Diagnosis, 10/12/2026

Đã merge PR #3 bằng merge commit 7f37752f162246b395dfdbe8b8742e2f7a542d58 sau kiểm tra
HEAD chính xác 5b053ae được user nghiệm thu, CI/mergeability/reviews/workflow/deployments.
Main local synced, merged tree bằng accepted tree; nhánh mới feat/knowledge-diagnosis.
[PR #4](https://github.com/hung981vpp/iterprep/pull/4) để review, không tự merge.

Engine diagnosis/engine.py độc lập FastAPI/PostgreSQL/OpenAI/Rasch: separate binary
marginals mỗi hypothesis, full-option likelihood, log-space posterior, immutable state,
model/version/fingerprint/context, independent-family ledger, explicit unknown outside
model và max expected binary entropy gain đúng System Design 10.3. Không tạo taxonomy
hoặc xác suất từ 216 nhãn ứng viên Muse, không coi một sai thành kết luận chắc chắn.
NO_EVIDENCE/INSUFFICIENT/LIKELY/QUALIFIED phụ thuộc policy tường minh; SYNTHETIC không
được runtime production bật kể cả đổi scope. Không ngưỡng production mặc định.

Bundle trong frozen assessment config settings được pin snapshot; start/restore check
exact qversion/family/option IDs và model/state compatibility. diagnosis_state giữ cả
posterior/boundary cũ, thêm state theo skill/scope. Answer/Rasch/Bayes/count/issuance/
receipt/audit nguyên tử dưới fence Phase 5; missing component explicit skip khác corrupt
activated state/update failure rollback. Không learner posterior/likelihood/tags/trace,
không đổi RoundRobinUUID hoặc engine psychometrics.py. Legacy Phase 5 snapshot không
model tiếp tục như cũ, không backfill. Không migration/schema/dependency production mới.

Baseline Phase 5 **362 backend PASS / 47 database PASS / 18 native PASS**. Local cuối:
**417 PASS / 0 FAIL / 29 native SKIP**, 168.90s; database **47 PASS / 0 FAIL / 0 SKIP**.
[Source CI 65c48b8](https://github.com/hung981vpp/iterprep/actions/runs/48510008160):
**446 backend PASS / 0 FAIL / 0 SKIP**, 205.59s, gồm **29 native PASS**. Ruff check/format
sạch (87 files), cả hai Flutter jobs và database PASS. Một warning Starlette/httpx cũ.
Local -p no:cacheprovider vì cache ACL/path lỗi; không bỏ test hoặc yếu assertion. Full
run đầu phát hiện adapter PGlite chưa serialize nested UUID arrays, đã sửa adapter và
rerun full PASS; native vẫn dùng UUID parameters thật. Không suy concurrency từ PGlite.

Hai simulation seed 247 / 300 learner tổng hợp / 8 họ / 3 scenarios byte-identical,
manifest khớp hash file thực; sensitivity prior/likelihood sai đặc tả được báo với
coverage/abstention, conditional precision/recall/F1 và Brier all. Independent Fraction
Bayes golden max error 2.22e-16, entropy gain error 5.55e-17, tolerance 1e-12. Output
chỉ SYNTHETIC/SIMULATION ignored, không participant/calibration/GACAT evidence.
[Mô hình, policy, golden, simulation và sequence](bayesian-knowledge-diagnosis.md),
[bàn giao/manifest/Git/file list](phase6-handoff.md).

Chưa có model/policy production thẩm định, learner diagnosis projection, model-authoring
UI, Learning Plan, GACAT/Agent/RAG/Pilot/full reassess/mobile UI hoặc empirical calibration.
Chưa deploy Cloud/VPS, không apply migration, publish framework/config thật hoặc sửa Muse.
Dừng tại PR #4 để ChatGPT review, không bắt đầu Phase 7.


## Phase 6 final review — 10/12/2026

PR #4 giữ nguyên thuật toán binary Bayes/log-space/entropy/IG đã nghiệm thu ở 64c2e2e;
AST mọi module-level engine function không đổi. Model/bundle metadata schema v2 thêm
attested content_hash và applications explicit framework/version/scale_link_version/
evidence_ref. VALIDATED mapping thiếu hash bị reject, không tự gắn hash hiện tại vào
model cũ; CANDIDATE null hash không được áp dụng. Start/restore đối chiếu content identity,
không dùng likelihood cũ cho stem/options đổi mà giữ IDs/family.

Một latest global config có thể phục vụ nhiều framework: validation toàn bundle trước
projection, không bỏ model hỏng ngoài phạm vi. Activate đúng model được khai báo; shared
skill/model cần application provenance riêng từng framework. Pin config ID/version,
source-bundle fingerprint, framework/version, active IDs/fingerprints/projected bundle.
Restore kiểm pin và immutable learner-goal FK. Framework không model vẫn Rasch/EAP; không
fallback config cũ, giữ compatibility Phase 5 thiếu diagnosis key. Model/bundle v1 cần
attestation/new version riêng nếu muốn dùng, không auto-upgrade hoặc backfill lịch sử.

Regressions mới: actual DRAFT/REVISE stem/options edit rồi review, stale hash bị chặn;
private/shared/no-model framework cùng latest config; broken nonapplicable model,
provenance/membership/ambiguity/link mismatch và rehashed activation/goal tampering.
Không schema migration/grant/dependency mới; eligibility và withdrawal fence giữ nguyên.

Full local cuối **442 PASS / 0 FAIL / 32 native SKIP**, 251.58s. Database/RLS **47 PASS**,
Ruff check/format sạch (88 files). [CI source 534f62c](https://github.com/hung981vpp/iterprep/actions/runs/48518228697)
**474 backend PASS / 0 FAIL / 0 SKIP**, 231.80s, gồm **32 native PostgreSQL PASS**; Mobile/
Admin jobs và database PASS. Một warning Starlette/httpx cũ, local vẫn no-cacheprovider.
Run đầu chỉ fail test mới do guard Phase 5 chặn trước nhánh intended; đã sửa fixture
scale pin để đi đúng diagnosis goal check, assertion không đổi và full rerun PASS.

Hai simulation mới seed 247 / 300 learner giả lập / 8 items / 3 scenarios byte-identical;
SHA mới 1138263ae786ff2e091088a6931eb5f069f0999b92341fafff6967e2bcf32b39 do metadata schema/content
hash/fingerprint, không numeric change. Tất cả 7.200 steps/metrics khớp artifact cũ, delta=0;
golden Fraction rerun max error 2.22e-16. Giữ nguyên ZIP accepted và 34 file evidence cũ.
[Mô hình/binding](bayesian-knowledge-diagnosis.md), [bàn giao final review](phase6-final-review.md).

Không sửa Muse, Cloud/VPS, dữ liệu learner thật hoặc tự đặt/thẩm định likelihood/policy.
Không GACAT/RAG/Agent/Learning Plan hoặc tái cấu trúc hệ thống. Nhánh feat/knowledge-diagnosis,
PR #4 chỉ cập nhật để review, chưa merge; dừng sau bàn giao.


## Phase 7 — GACAT & Adaptive Assessment, 10/12/2026

Merged PR #4 exact accepted HEAD 036a490 bằng merge commit 7e908f9, đồng bộ main rồi
branch feat/gacat. Implement pure RANDOM_V1, RULE_BASED_V1, IRT_CAT_V1 và GACAT_V1;
legacy RoundRobin/eligibility AST và hai engine Rasch/Bayes giữ nguyên. GACAT dùng
4×expected Fisher, maximum binary entropy gain, published role weight/max và normalized
coverage deficit theo System Design. Không production defaults, min-max theo pool hoặc
redistribution khi missing diagnosis. Content/model/scope/state hỏng fail closed.

Policy server có phiên bản, explicit framework coverage scopes/exclusions/seed/rule/weights;
snapshot immutable, restore xác minh, không hot-swap. Shared hard eligibility/withdrawal
fence, primary-family coverage feasibility và remaining budget áp dụng mọi strategy mới.
COVERAGE_LIMIT không công bố nếu thiếu evidence; selection không update posterior.
Atomic answer/Rasch/Bayes/issuance/exposure/receipt/audit rollback khi scoring lỗi;
read-only consistent GET, publication guards, RLS và learner DTO an toàn không đổi.
Không migration/grant/dependency mới. Chi tiết ở [GACAT](gacat-algorithm.md).

Baseline 474 backend / 32 native. Full local 492 PASS / 45 native SKIP / 0 FAIL;
51 test mới local PASS sau ca đa framework bổ sung. DB/RLS 47 PASS; Ruff sạch 95 files.
[CI source 0830b13](https://github.com/hung981vpp/iterprep/actions/runs/48531892874)
**538 backend PASS / 0 FAIL / 0 SKIP**, gồm **45 native PostgreSQL PASS**, 316.86s;
47 DB/RLS PASS; Mobile/Admin và cả ba simulation smoke PASS. Native có controlled
interleavings issuance/publication/withdrawal, rollback/replay và consistent reads;
không báo PGlite là concurrency verification. Không làm yếu assertions Phase 4–6.

Hai full synthetic studies: 11 scenarios × ba seeds × bốn strategies × 24 virtual
learners/seed, 3.168 sessions / 6.336 skill estimates / 34.560 response steps mỗi run.
JSON và hai CSV byte-identical, hashes từ bytes file thực, timing riêng. GACAT RMSE .6429
hơi kém IRT-CAT .6286, Brier .0543 tốt hơn .0788 trên fixture. SD .55 khiến mọi method
đều hết 12 câu ở fixed/common adaptive stop; không có bằng chứng giảm số câu. Coverage
100% ở A/B, shortage bị chặn trước issuance và ability null. DGP/likelihood có mismatch
đã khai báo; không phải empirical validation hoặc exact matched-model simulation.

Không Muse/private data/credentials/participant data lên Git; audit 528 private content
signatures, giữ nguyên Muse và accepted Phase 4/6 evidence. Raw synthetic artifacts
ở output/research/phase7-gacat-study-v1 ignored. [Bàn giao, metrics, file list, SHA và giới hạn](phase7-handoff.md).
Chưa production weights/config/bank/model/stop policy thẩm định, large-bank performance
hoặc study thật; chưa Agent/RAG/Learning Plan/full mobile/reassess/Pilot/calibration.
Không deploy Cloud/VPS, không publish framework/config thật hoặc tự chuyển Phase 8.


## Phase 8 — AI Agent & RAG, 10/12/2026

Implement một StateGraph với deterministic context/needs/retrieve/generate/validate/retry/
fallback flow. OpenAI Responses structured output (strict wire records, no tools/store,
SDK retry=0), embeddings và S3-compatible R2 adapters; fake provider/MemoryStorage test-only.
Dependencies pin openai 3.66.0 / langgraph 1.3.1 / boto3 1.44.22 và 46 dependency constraints,
verified Python 3.13 + pip check. Model IDs/dimensions/thresholds/quota/retries explicit trong
versioned operation_configs, không default hoặc tự chọn production policy.

Text/Markdown expert ingestion: private media key, raw checksum, deterministic chunk IDs/
locators/text_hash/version, registry dimensions, all-chunks transaction, retry lease/receipt,
READY rồi explicit activation. ACTIVE source/chunks và bound media metadata được bảo vệ.
Cosine retrieval exact model/skill/framework/level/tech/scope/threshold, phân biệt no-source
với provider/DB/hash error. Source withdrawal và finalization serialize bằng fence mới;
result sử dụng nguồn retired bị withhold trên GET nhưng history không bị viết lại.

Context chỉ từ published ability results và current compatible scope/live evidence, qualified
fingerprint-bound misconception metadata, prerequisites và progress counts hợp lệ của ACTIVE
plan cùng assessment. Không prior-as-ability, answer key/private bank/PII/token/raw posterior
đến provider. Agent không có DB/tool execution, không sửa engine hoặc kết luận MET/BELOW.
PLAN là internal DRAFT contract cho Phase 9; GENERATE persist origin AI/ai_run_id/source links
vào question_versions DRAFT, numeric b/IRT null. Semantic/near-family quality UNKNOWN, cần
expert; không tự PRACTICE_READY/APPROVED/CALIBRATED hoặc issue practice.

Idempotent QUEUED creation, SKIP LOCKED owner-scoped claim, bounded attempts/short recoverable
lease/overall deadline, stale-worker rejection, atomic terminal/candidate/audit. No transaction
trong external call. Existing reservation khác rolling-window quota: charge worst-case units
cho mọi job kể cả terminal, không gọi units là actual cost. Crash unknown usage explicit,
không exactly-once provider invocation claim. No source fallback -> FAILED; valid retrieved
resources -> nonpersonalized FALLBACK, không bịa personalized plan hoặc câu hỏi.

Migration local/CI duy nhất 20261210114932: restricted NOLOGIN entrypoints, minimal source/config
grants, trigger guards/indexes và narrow boolean predicates/candidate sink. Deferred readiness
constraints được flush trong sink, không cấp agents quyền bank SELECT/INSERT. Không new table/
column/enum hoặc Cloud apply. Full regression, native, evaluation và CI thực tế ở [handoff](phase8-handoff.md).

Evaluation chỉ FAKE_PROVIDER/SYNTHETIC: six labelled queries + no-match, seven generation/error
cases, repeated deterministic bytes và timing riêng. Expert rubric PREPARED_NOT_SCORED; chưa
live provider/resource/budget authorization, ingestion window billing ledger, global scheduler,
PDF parser, semantic expert validation, large-corpus retrieval benchmark hoặc full learning UI.
Không sửa Muse, Rasch/EAP, Bayes, GACAT formula/weights, historical research hoặc learner data.
Dừng tại PR #6 để review, không merge hoặc bắt đầu Phase 9.


Phase 8 verification: full local **556 PASS / 0 FAIL / 52 native SKIP**, 285.08s;
DB/RLS **50 PASS**; pip check sạch; Ruff full scope **113 files** sạch.
[Source CI 37b4a02](https://github.com/hung981vpp/iterprep/actions/runs/48547456691)
**607 backend PASS / 0 FAIL / 0 SKIP**, gồm **52 native PostgreSQL PASS**, 399.65s;
50 DB/RLS, Mobile/Admin và cả bốn research smoke PASS. Một thêm retry-after-failure
test đã PASS local sau source CI; HEAD cuối được kiểm full CI riêng tại PR #6/bàn giao.
Không suy native verification từ PGlite. Two seven-case evaluation outputs byte-identical,
SHA 77c581ba180fe99b7f93c9d743305da8da21b10279cbc08be8b9d5ef7fee7a50; case/metric mẫu số
và failure history ở [phase8-handoff.md](phase8-handoff.md). Live OpenAI/R2 NOT_RUN.

## Phase 9A — Learning and reassessment backend

PR #6 was merged after exact accepted-HEAD/CI/workflow checks. The feature branch implements
bounded scheduling/maintenance, independent ingestion quota, learner-confirmed plan lifecycle,
expert-gated AI practice, safe progress/history, independent REASSESS, compatible comparison
and DRAFT adjustment. Engines/Muse are unchanged. [Phase 9A handoff](phase9a-handoff.md) records
synthetic backend/HTTP/native verification. No Cloud migration, VPS, live OpenAI/R2 or Phase 9B UI.


Phase 9A verification boundary: database/RLS 56 PASS and focused preflight/Learning 28 PASS;
Ruff check/format 127 files. Final full backend/native counts and exact-HEAD Actions are
recorded in Draft [PR #7](https://github.com/hung981vpp/iterprep/pull/7) and its delivered
SHA-256 evidence manifest. Native tests use PostgreSQL 17 CI, not PGlite concurrency claims.
An initial scheduler maintenance-wait failure was fixed without relaxing claim assertions;
see the handoff's failure history. Live OpenAI/R2 remain NOT_RUN.

## Phase 9A final review

Focused fixes bind learning milestones to exact post-learning reassessment evidence, add
stale ACTIVE-plan replacement recovery without progress carry, and restore immutable Learning
job replay after state changes. New local-only migration adds guarded evidence, no broad grants.
[Review report](phase9a-final-review.md) and PR #7 contain contracts and final verification.
No engine, Muse, Cloud/VPS or Phase 9B change.


## Phase 9B.0A-A2: provider configuration (review pending)

A1 PR #15 was owner-authorized merged at `910bcea0b2031704078efa59cb0810dc68bc217f`;
main Checks passed before A2 branched. A2 adds local-only immutable provider and
credential revisions, AES-GCM envelopes, signed operator policy registries/head CAS,
independent provider-test admission/reservations, restricted identities and secret-safe
Admin management/read APIs. See [configuration control plane](ai-provider-configuration.md).

A2 cannot execute a test, verify an operational provider or activate ai-v2. A3 runtime
routing/worker integration, A4 derived indexes, A5 UI and A6 authorized live acceptance
remain unavailable. No Cloud migration, login provisioning, deployment or live API/R2
operation was performed. Existing AI/learning/assessment workflows remain unchanged.

Validation results and review handoff are recorded in [A2 handoff](phase9b0a-a2-handoff.md).


### A2 review follow-up F01-F04 (review pending)

Scoped cumulative schema-2 permits, DB/service deadline coverage, safe complete audit
refs/epochs and source-correct rollback are implemented locally. Migration is additive;
old unscoped grants remain immutable history and fail closed for admission. Current
source/settings are copied into a separate DRAFT with explicit lineage. A2 activation
and provider execution remain blocked. See [review map](phase9b0a-a2-review.md).

No Cloud migration, live/provider request, deployment or A3 implementation is included.
Final exact-head CI evidence and test counts are recorded with PR #16/handoff manifest.


### A3 runtime resolver and provider-test worker (pending review)

Implemented [exact runtime resolution/contracts/facade and private provider-test worker](ai-provider-runtime.md),
immutable suite/schema/lease pins, bounded scheduler/recovery, shared managed-call
concurrency ledger, dedicated restricted capability and additive local migration.
API/existing AI worker inject the resolver; ai-v1 graph/business gates retain behavior.
Full learner-v2/index admission stays fail-closed until A4; provider promotion/live
acceptance stay A6. No A4/A5/A6 implementation or Cloud/VPS/CD change. Synthetic tests
cannot verify an operational provider. Final-head test and CI evidence is in the A3
Draft PR; native validation is distinguished from local PGlite/Windows.


### A4 derived indexes (review pending)

Separate corpus/space/vector lineage tables, explicit equivalence, copy-only/mixed builds,
independent ingestion quota/worker, runtime pins and derived retrieval are implemented.
See [A4 contracts and verification limits](rag-derived-indexes.md). Legacy ai-v1 is
preserved. Operational activation remains A6-gated; full positive ACTIVE ai-v2 DB flow
is NOT_RUN, while pure synthetic graph composition and DB build tests are distinct.
No A5 UI, live request, Cloud reindex/migration or VPS/CD mutation.


### A4 follow-up to reviewed HEAD 347468d (PR #19)

F01 bounds verified reuse to one copy edge; copied vectors preserve and revalidate the
original producer/check/finished-call/policy/time plus the required equivalence.
Multihop B -> C is explicitly unsupported. F02 restricts general corpus operations to
Admin/tn_operations; Expert ingestion is exact-source/owner scoped through tn_rag.
F03 adds checksum-verified upload acknowledgement before claim/read, conditional-create
storage replay and consistent pending source/media cleanup without refunding history.
Managed source activation has no dependency on the legacy OpenAI key. F04 separates
current-call authorization from saved-result/plan provenance: auth-only provider
retirement preserves eligible historical content; integrity/source/evidence withdrawal,
operation replacement and Phase 9A recovery remain enforced.

Regression evidence and exact-head CI are recorded in PR #19. Local PGlite/storage
fixtures do not establish native concurrency. The controlled native upload/claim test
uses real PostgreSQL connections in CI and proves no SQL fence spans storage I/O.
A6 activation/promotion triggers remain enabled. No positive ACTIVE ai-v2 database
session is claimed; that gate remains NOT_RUN. No A5/A6/live/Cloud/R2/VPS/CD mutation.


A4 F04 final capability correction after 74a04ac adds a dedicated read-only historical
provenance interface for tn_learning/tn_agents. Historical consumers read exact signed
security proofs from that interface; no runtime authorization, generic policy lookup,
credential/table access or call-ledger DML is granted to Learning. Native restricted-login
boundary tests and unchanged activation-trigger rejection are recorded in PR #19.
Full positive ACTIVE ai-v2 integration remains NOT_RUN; no A5/A6 or hosted mutation.


### A5 Admin Web provider management (accepted and merged)

A4 merged at f55da62 after approved exact HEAD and successful Checks; main CI
49493396092 PASS. Separate A5 branch adds Vietnamese Admin-only provider/credential
revision forms, test submission/status lookup, policy/readiness views, operation
DRAFT/history/impact/rollback, derived index/reindex/quality/draft-binding views,
light/dark responsive design and API/widget contract tests. See
[Admin provider management](ai-provider-admin.md) for exact routes and contract limits.
Unsupported test-history listing, detailed capability/usage and quota-remaining reads
are explicitly unavailable; no backend endpoints are invented. A6 activation stays
blocked. No production fake-provider switch, runtime/algorithm change, Cloud migration,
R2/VPS/CD mutation or live provider request. Exact test/CI evidence is in the A5 Draft PR.

A5 was approved at b72a729 and merged by merge commit 40f56cd (PR #20).
Main Checks 49501145121 has all required jobs successful; the PR-only image job is
intentionally skipped on main pushes. A5's review/CI evidence remains in PR #20.

### A6 authorized-live acceptance preparation (review pending)

See [A6 runbook](provider-live-acceptance.md) and [handoff](phase9b0a-a6-handoff.md).
The offline exporter derives exact production schema/input hashes, keeps Generation
and Embedding independent and writes immutable UTF-8/LF requirements with a verified
SHA-256 manifest. It cannot authorize or execute calls, access secrets or promote a
provider. Admin job cancellation now rechecks the captured session, account, permission
and repository after confirmation, including a new session for the same account.

Live provider compatibility, semantic AI quality and positive ACTIVE ai-v2 integration
remain NOT_RUN. The last is BLOCKED by the current verification endpoint, service
activation refusal and unconditional SQL activation guard; no fixture, trigger bypass
or historical VERIFIED insert is used to claim acceptance. Owner approvals for exact
credential/data scope/spend and an independent Embedding selection are still missing.
No production/Cloud/VPS/R2/CD changes, signed operational policy import or live call
occurred. This is preparation and blocker evidence, not completed A6 activation.


### A6.1 verification and activation gates (review pending)

PR #21 accepted at ec5d5ce and merged with exact-head guard at
73b80654002d5818e0dae7d40ff5235866c76905; main Checks 49505675170 PASS before handoff.
[A6.1 contract](ai-verification-activation.md) implements signed per-purpose acceptance
in the existing SECURITY registry, immutable provider verification proofs and complete
VERIFIED_V1 operation bindings. Activation replaces only the reviewed unconditional
refusal with full Admin/impact/CAS/trust/evidence/permit/index gates and atomic audit/
receipt. Existing legacy drafts, algorithms, source withdrawal, lineage and learning
recovery remain guarded. Quota/lease guards unwrap ai-v2 only after snapshot checks.

Isolated positive TEST verification, derived index and managed PLAN_DRAFT job exercise
the actual guarded path without successful LIVE_COMPATIBILITY rows, OPERATIONAL
promotion, trigger bypass or runtime fake-provider switches. Native CI adds ordered
activation/withdrawal, two-caller CAS, rollback and real restricted-role tests. Admin
Web uses exact proof refs and session-bound confirmations. PR evidence records actual
local/CI counts. Operational live acceptance, real credentials, semantic quality, Cloud
migration and VPS/R2/CD actions remain NOT_RUN. Stop for A6.1 review.


### A6.2 self-hosted Embedding preparation (review pending)

[Acceptance update](a62-self-hosted-embedding.md) records the independent self-hosted
candidate and existing local Funnel/9router blocker. Optional signed SECURITY grants
pin exact Embedding-only .ts.net URL and individual peer addresses across every guard;
public-only admission stays the default. TLS, peer pinning and denied networks remain.
No migration or operational policy, live call, credential, public exposure or hosted
mutation is performed. Model/dimensions/auth, Serve-only isolation and owner spending/
execution approval remain unresolved; live NOT_RUN. Learner UI can progress separately
with isolated fixtures without claiming end-to-end live provider acceptance.


### Phase 9B.1 Learner Assessment UI (review pending)

[UI contract](learner-assessment-ui.md) replaces the closed preview adapter with the
existing authenticated readiness/session/INITIAL/answer/lifecycle API contracts.
Single-flight stable-key retry, current GET after immutable receipt, safe result gates,
Warm Editorial/Cupertino and light/dark responsive fixtures are implemented. Backend
measurement/diagnosis/selection and database assertions are unchanged. Synthetic HTTP/
repository fixtures are test-only; no app fake-provider mode or production publication.
Self-hosted Embedding remains live NOT_RUN behind external prerequisites in PR #23.
This slice does not claim physical-device, real-learner end-to-end, full learning/
reassessment/history UI or operational AI activation. Actual test/CI evidence is in its
separate Draft PR; .vscode and optimized CI are preserved.


### Phase 9B.2 — Competency Profile UI

- `/competency` now composes authenticated current-goal summary, exact published
  framework and safe assessment-result reads. Displays stored targets, names,
  evidence counts, backend status, theta and available posterior SD.
- Explicit loading/empty/insufficient/stale/permission/error states; observed
  goal/version/evidence mismatch hides numerical cards. No invented percentages,
  client-side ability calculation or internal diagnosis exposure.
- Completed assessment links pin goal/assessment; current-goal exit and existing
  terminal reconciliation remain available. Learning navigation is prepared only;
  AI generation/plan UI remains Phase 9B.3.
- Warm Editorial/Cupertino/Be Vietnam Pro and existing app Liquid Glass wrapper;
  responsive/light/dark fixture coverage and screenshots. Test-only synthetic
  records are not an operational fixture switch.
- No backend business/schema/algorithm change. A6.2 live acceptance remains pending;
  no provider/Cloud/VPS/R2/CD action. Read consistency and verification limits are
  documented in [competency-profile-ui.md](competency-profile-ui.md).


### Phase 9B.3 — AI Learning Plan UI (Draft review)

- Learning and AI tabs now use existing authenticated readiness/job/plan/recovery
  contracts; explicit generation, materialization and learner confirm/reject.
- Per-user/goal ID-only journal restores acknowledged jobs, plans and uncertain
  requests; stable replay key/body, three-attempt bound, current GET after receipt,
  account/goal/confirmation guards. Server active/history restoration needs no AI
  output cache; no learner job-list endpoint is invented.
- Skill-linked task objectives/criteria/source references, server progress, stale
  ACTIVE replacement readiness and explicit replacement drafts. No automatic plan
  activation, carry, generic chatbot, fabricated content or ability calculations.
- Responsive Vietnamese Warm Editorial/Cupertino/Be Vietnam Pro and inherited Liquid
  Glass; light/dark synthetic draft/active screenshots and offline contract/widget
  coverage. See [learning-plan-ui.md](learning-plan-ui.md) for actual tests and limits.
- A6.2 live/operational provider acceptance remains pending. No Cloud/VPS/R2/CD,
  algorithm, schema or backend business change. Practice/task-completion/reassessment
  UI and physical-device/live end-to-end acceptance are not claimed here.


Phase 9B.3 F01 review fix: account/goal-scoped serialized journal CAS with additive
revision and exact operation identity, shared single-flight dispatch across controller
rebuilds, and current persisted attempt reservation. Late ACK/rejection cannot replace
newer checkpoints; valid late navigation receipts remain recoverable. Legacy v1 keys/
body/attempts are retained. Controlled offline concurrency regressions extend existing
Learning tests. No backend, dependency, infrastructure or Practice UI change.


### Phase 9B.4 — Learner Practice UI (review pending)

[Practice UI contract](learner-practice-ui.md) connects active-plan STUDY/PRACTICE
tasks and historical task views to the existing authenticated API. Explicit generation
with three difficulty options, job/item restoration, stable-option answering, grounded
hints, reports, permitted explanations, paged history and server-authoritative progress/
completion are implemented. Prerequisites, unusable plans, expiry, source withdrawal,
account/goal changes and uncertain responses have guarded recovery states. Shared
revision-CAS/single-flight coordination preserves Learning F01 and the cumulative
three-attempt bound. No automatic issuance/generation or client competency calculation.

Full Mobile: 321 PASS (82 new Practice cases); accepted Learning CAS: 16 PASS;
relevant backend: 81 PASS in isolated PGlite. Analyze/format/Ruff PASS. Unchanged CI
owns full native PostgreSQL/RLS validation, reported on the exact Draft PR HEAD.
Synthetic light/dark screenshots and fixtures are offline evidence only. REASSESS
navigation is prepared without starting INITIAL or completing a milestone; 9B.5 is
not implemented. Live A6.2/device/native build acceptance remains NOT_RUN. No backend
business code/migration, algorithms, Cloud/VPS/R2/CD, research or .vscode changes.
PR #26 merged at 0cd20d6 after exact approved HEAD and full CI PASS.


### Phase 9B.5 — Reassessment, comparison and adaptive learning loop (Draft review)

[Mobile contract and DTO limits](reassessment-learning-loop-ui.md) connect exact
current-goal/active-plan/task/baseline REASSESS readiness and explicit start to the
existing assessment lifecycle. Session mode/baseline are verified through exact owned
history entries, not inferred from measurement_mode. Missing identity fails closed.
Server comparison values/uncertainty are displayed without percentage or causal claims;
exact assessment IDs complete milestones only through existing temporal/evidence guards.
Valid early measurements retain history and permit an explicit new independent attempt.

ADJUST requires the server-completed milestone pin and reuses durable Learning jobs,
materialized drafts, citations and explicit confirmation. Parent versions/carry counts
remain server-owned. Assessment history is authenticated and explicitly paginated.
Reassessment journals reuse revision-CAS/single-flight with exact scoped identities and
three-attempt replay across rebuild/restart. Vietnamese responsive light/dark fixtures
exercise the complete loop through learner-confirmed replacement.

Mobile 390 PASS; new Reassessment suite 68 PASS; relevant backend 120 PASS (PGlite).
Analyze/format/Ruff PASS. Full unchanged native PostgreSQL/RLS CI is reported on the
new PR HEAD. Live A6.2/provider, real-device and native build acceptance remain NOT_RUN.
No backend business code, migration, algorithm, threshold, publication/temporal policy,
research, Cloud/VPS/R2/CD or .vscode change. PR #27 merged at dfa1c77 after full CI PASS.


Phase 9B.5 F01: generic Assessment verifies exact mode/baseline through authenticated
history and the legacy adapter rejects REASSESS mutation. A persistent account/session
owner resolves the original scoped journal; Assessment/History recovery reuses its
single-flight, pending key/body and cumulative attempts. Foreign/stale sessions have
explicit replay-before-cancel recovery; truly unbound sessions have a fenced cancel-only
journal, including lost terminal ACK restoration. No scope/mode guessing or automatic
INITIAL. Local full Mobile 407 PASS (17 new F01 cases), analyze/format/Ruff PASS. Full CI
is reported on the updated PR #28 HEAD. Backend algorithms, Design System worktree,
shared theme, .vscode, infrastructure and live acceptance are unchanged; 9B.6 not started.


PR #28 focused terminal recovery: definitive assessment_terminal rejection reconciles
an authenticated exact-session GET and identity before recording TERMINAL_RECONCILED,
separate from successful cancellation. Settled recovery no longer shadows current
navigation; original key/attempts/owner remain immutable, uncertain or failed reads
remain pending. Full Mobile 418 PASS, new focused cases 11 PASS, analyze/format/Ruff
PASS. CI status belongs to the new PR HEAD; no merge or Phase 9B.6 implementation.


### Phase 9B.6 — Functional Admin completion (Draft review pending)

See [functional coverage and Gemini integration contract](admin-functional-completion.md).
Replaces overview, sources, reports, accounts and audit placeholders with authenticated
server-backed workflows. Reuses completed Questions/Reviews and provider/index settings.
Adds managed source ingestion form, safe import history and exact-content Expert practice
release. Narrow local migration adds guarded metadata/commands only, preserving capability
separation, withdrawal/last-Admin invariants, immutable receipts and atomic audit.

Shared themes/components/navigation styling, Gemini worktree and .vscode are untouched.
A6.2 live acceptance remains pending; no Cloud/VPS/R2/CD or research/algorithm change.
Actual local validation: backend exhaustive non-native CI assignments **1169 PASS / 0 FAIL**;
the full 1289-node inventory is accounted for exactly once with **120 native PostgreSQL
SKIP / NOT_RUN locally** (Docker daemon unavailable). Native tests remain a required CI
gate, including two new controlled connection/role/rollback tests. New focused console
integration: **9 PASS** (included above). Database/RLS: **76 PASS / 0 FAIL / 0 SKIP**.
After integrating the independently merged Design System main, full Admin Web:
**108 PASS / 0 FAIL / 0 SKIP**, including all unchanged Design System assertions.
Flutter analyze, Ruff check/format and diff checks PASS. Shared theme/component source
remains identical to main. Final-head CI is reported on Draft PR #30; local SKIP is not
reported as concurrency PASS. No physical-device or live-provider acceptance claimed.


Phase 9B.6 final review F01: Expert console commands now acquire the existing identity
fence shared before current authorization and receipt lookup; account lock/revoke retains
exclusive acquisition. Ordered SQL-only fencing covers downstream source/report waits,
atomic audit and immutable replay. Eight controlled real-connection PostgreSQL regressions
were added to the existing native shard. No frontend/shared UI, grant, engine, hosted
resource or optimized-CI change. Focused local console integration: 9 PASS; database/RLS:
76 PASS; Ruff check/format PASS. Native concurrency must be verified in CI (local Docker
daemon unavailable); final-head CI evidence is recorded in PR #30.


### Phase 9B.7 — Product Acceptance preparation (documentation only)

PR #30 merged as 7763e19bfcc8e27bfeb53fabe7853c743cf5eaec after verifying approved
HEAD/main and full CI. See [readiness audit](product-acceptance-readiness.md),
[A6.2 exact operator approval sheet](a62-operator-approval-checklist.md) and
[Learner/Admin/Expert scenarios](product-acceptance-scenarios.md).

Main-workspace .env lacks Supabase origin and all nine module DSNs; ignored staging.env
holds only the original three configured DSNs, not automatically loaded. No listener
at 8000 was observed. Historical emulator GET /v1/goals 503 is not claimed still live;
an isolated missing-config probe reproduces fail-closed 503 with a synthetic verified
identity, versus expected 401 without Bearer. No real user/Cloud connection was tested.
Inventory: 24 source migrations; hosted applied/pending/roles/ACTIVE data NOT_QUERIED.
Worker managed-only CLI prerequisite gap and private storage/provider/measurement
readiness blockers are documented, not repaired by dummy settings or fixture activation.
Offline A6 exporter: PREPARED_NOT_AUTHORIZED, external_calls=0, exact-byte hash verified.
All real product scenarios and live acceptance remain NOT_RUN. No feature, Gemini
worktree, presentation/theme, .vscode, optimized-CI or hosted infrastructure changes.


### Phase 9B.7 — focused runtime readiness (Draft review pending)

Approved preparation PR #32 merged as 90583d2fec1f8fe36df65bf2b216870494420f4a.
[Runtime/operator checklist](runtime-readiness.md) supplies exact per-process fields,
two explicit-approval read-only SQL inventories for 24 migrations/ten identities and
metadata readiness, backup requirements and phased Auth -> /me -> /goals/catalog startup.
Cloud/current login existence and hosted data remain NOT_INSPECTED, not guessed from DSNs.
No credentials from staging.env were printed, copied or provisioned.

scripts/ai_worker.py now composes managed-only execution with legacy=None when no
OPENAI_API_KEY is configured. ai-v1 still needs an explicit adapter, invalid ai-v2 never
downgrades, and all existing authorization/admission guards remain. Offline CLI/API
regressions and isolated SQL/query/managed worker tests validate this change; live
authentication, database restoration and providers remain NOT_RUN pending operator setup.
No optional capability becomes mandatory for API startup; no feature/UI/Gemini/.vscode/
optimized-CI or infrastructure change.

Runtime local verification: 99 Auth/resolver/CLI/API PASS + 25 activation/ingestion PASS
+ 2 read-only SQL fixture PASS = 126 distinct targeted PASS, 0 FAIL, 0 SKIP. No Cloud
inspection or live provider/worker execution claimed. Full PR CI remains review gate.


### Cloud Migration Rollout Plan — preparation only

[Rollout plan](cloud-migration-rollout-plan.md) consumes operator-reported READ ONLY
inventory: 18/24 recorded, six pending A2/A2-review/A3/A4/A6.1/Admin migrations; 3 LOGIN,
4 NOLOGIN, 3 absent API roles; legacy schema/security metadata incomplete. Readiness was
not run due to missing schema. The plan pins exact Git/LF hashes from approved main
0f24c8a88471868a08586dfd606ff0b9335f3651, identifies 9 created roles/12 created tables,
nullable legacy additions, named constraint/rename/owner conflicts and per-file recovery.
Supplemental catalog preflight/postflight SQL is prepared, not executed on Cloud.

Priority is local Auth/Identity/Learning using operator-authorized configuration, then
compatibility/backup/rehearsal gates, formal migration/history runner and separate
NOLOGIN provisioning. Current VPS image/source identity is now operator-reported; full
predicate/column-grant equivalence and restore-tested backup remain blockers. No hosted
mutation, real-data backup, provisioning,
password change, provider request, new migration, runtime/UI/Gemini/.vscode/CI change.
Local restoration and actual VPS compatibility are NOT_RUN, not inferred from old health.


### Exact deployed source compatibility — static review only

Operator reports one healthy API at c09bb7e4609b03d8a1ef2548515ea0ba39ff66e5, digest
sha256:d6f973b7fb908f5090edd6c5605e767c752525955986d151b311ac8624a34583,
and no observed worker/timer. Its 18 migration blobs match the approved baseline exactly.
[Compatibility matrix and recovery](vps-c09bb7e-compatibility.md) cover all six additions,
legacy ai-v1/NULL pins, receipt writes, RAG source policy and preserved sink wrapper.
Conditional static compatibility does not establish runtime success or zero downtime;
DDL can exceed old API's five-second DB timeout. Current module configuration is unknown.
Exact-image/schema rehearsal, queue inspection, backup and catalog/grant checks remain
NOT_RUN or pending operator approval. No .env/credentials, VPS, Cloud or user UI changes.


### Supplemental rollout checks and authorized synthetic rehearsal

[Dashboard guide](cloud-rollout-dashboard-guide.md) documents 13 independent READ ONLY
preflight / 12 postflight blocks with explicit EXPECT/STOP, exact catalog fingerprints,
owners/security/grants and ingestion/job/private-media-marker aggregate counts. Inventory
is derived automatically from unchanged migration blobs: 80 function names, 6 rename
targets, 71 explicit / 90 actual new indexes. Source-derived metadata fixture has no
business data. scripts/cloud_rollout_catalog.py regenerates/checks both SQL documents.

scripts/cloud_rollout_rehearsal.py ran deployed c09bb7e source on isolated PostgreSQL
17.12 + vector0.8.2: 7/7 committed states, 35 HTTP projections, receipt replay and legacy
sink checks at every stage, 6 rollback/history-gap cases and 25 READ ONLY blocks PASS.
Native DDL reproduced the old five-second DB timeout. Synthetic authentication/fake
provider only; no activation trigger bypass. Exact image, production TLS/Auth, actual
CLI history-runner atomicity and hosted operations remain NOT_RUN. See sanitized
[report](operations/cloud-rollout-rehearsal-report.json). No business/migration/CI/UI/
Gemini/.vscode changes, real-data backup, role provisioning or hosted/provider mutation.


## M3 — RAG và vòng học độc lập Generation

Tái sử dụng toàn bộ API/UI/engine hiện có. Tooling nghiệm thu dùng database và
learner synthetic riêng, fake provider, không phải kết quả năng lực M1/M2 hoặc
AI thật. Corpus sáu nguồn/tám chunk đã kiểm tra retrieval và citations qua RAG
SQL hiện có; không phải đánh giá chất lượng BGE-M3. Xem
[mốc M3 và cách tái lập](m3-learning-loop.md). Không có thay đổi Cloud hoặc gateway.

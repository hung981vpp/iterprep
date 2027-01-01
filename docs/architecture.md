# Kiến trúc và quy ước triển khai

Tên sản phẩm là **IterPrep**, repository/Flutter project `iterprep`, Web Admin
`iterprep-admin` (Dart package `iterprep_admin`) và backend `iterprep-api`.
Android Application ID và iOS Bundle ID thống nhất `click.hwungg.iterprep`;
callback native `click.hwungg.iterprep://login-callback`. Supabase Cloud tên
`iterprep` vẫn giữ ref `yfckoueypahwxajjhqmb`, dữ liệu và các capability role hiện có.
Các prefix lưu phiên cũ và namespace UUID không đổi khi đổi thương hiệu.

Mobile dùng Google Sans đóng gói offline cho toàn bộ chữ, gồm tiêu đề, ô nhập,
nút, thanh tab và AI Agent; Admin Web cũng dùng Google Sans đóng gói offline.
`AppTypography.family` và `AdminTypography.family` là nguồn font chung của mỗi app;
Admin dùng cùng font cho theme Kite/Shadcn và màn tải HTML ban đầu.
Thanh điều hướng chính Mobile là thanh phẳng Cupertino sát đáy, nền theo theme,
đường phân cách mảnh và 5 tab cố định. Tab đang chọn dùng icon đặc cùng chữ đậm
màu nâu; không có khung viên nang nổi. Thanh nằm ngoài vùng cuộn, tự giãn theo
cỡ chữ và giữ safe area. Khi nhập chat AI, thanh ẩn và giữ vị trí đọc hội thoại.
AppPage mặc định có AppNavigationBar cố định theo tên màn và điều khiển Back
cho màn con; vẫn nhận navigationBar tùy chỉnh. AI Agent, login và onboarding
dùng cùng thanh qua scaffold riêng. Nền đặc, phân cách mảnh, Google Sans và safe
area nhất quán; chiều cao tăng theo cỡ chữ, vùng chạm tối thiểu 48px. Status bar
đổi tương phản theo nền. Xem [app bar toàn Mobile](mobile-navigation-bars.md).
AppPage có trạng thái loading tùy chọn, dùng SliverFillRemaining để đặt chỉ báo
giữa vùng nội dung sau safe area/app bar. Refresh control vẫn ở cùng scroll view;
Đánh giá chỉ dùng loading toàn vùng khi chưa có phiên để giữ nội dung bài đang làm.
Onboarding thuộc feature `career`:
controller giữ bản nháp ba bước trong bộ nhớ theo tài khoản; lưu qua `goalProvider`
và repository hiện có. `/start` chọn trang theo mục tiêu đọc từ API, không đánh
dấu hoàn tất bằng cờ local. `/onboarding` có header/footer cố định và chỉ cuộn
vùng lựa chọn. Lỗi đọc mục tiêu có retry; không được suy luận là người mới.
Danh sách vị trí gọi `GET /v1/catalog/roles`, lấy `id/code/name` đang hoạt động
trong `app_private.career_roles`; provider tải lại mỗi lượt vào onboarding.
UI chỉ ánh xạ icon/mô tả theo code, không giới hạn các vị trí được API trả về.
Lỗi/trống không có danh sách thay thế cố định. Công nghệ/khung công bố được
lọc theo `career_role_id` và cấp độ, lưu bằng framework ID; lựa chọn nháp không
được ghi vào cache mục tiêu cũ. Intern/Fresher vẫn là hai cấp độ của onboarding.

Trang chủ Mobile là dashboard mini: mục tiêu gọn, phiên đánh giá đang mở, nhiệm vụ
lộ trình, bước tiếp theo, lối tắt và hoạt động gần đây. Home ghép các repository
đọc Assessment/History đã có với goal/learning projection, chỉ tải khi xác minh
được mục tiêu và tài khoản. Số câu thuộc phiên cùng goal; tiến độ là số nhiệm vụ
COMPLETED trên lộ trình ACTIVE/cùng goal/còn dùng được, không phải điểm năng lực.
SKIPPED không tính hoàn thành. Lịch sử chỉ hiển thị bản ghi mới nhất từ trang
đầu, không suy ra tổng số phiên. Loading/lỗi khác với dữ liệu trống đã xác nhận.
Giữ ưu tiên thao tác học đang chờ xác minh và route của nhiệm vụ cụ thể.
Khi có phiên đánh giá cùng mục tiêu đang mở, thẻ bước tiếp theo mở lại luồng
Đánh giá hiện có; không tự bắt đầu, tiếp tục hay gửi đáp án thay người học.
Header tràn ngang, họa tiết chéo và cạnh dưới cong theo ảnh tham khảo, giữ nguyên
palette kem/navy/nâu và logo IterPrep. Lời chào lấy displayName từ Auth, không gọi
profile API, đổi theo giờ địa phương: sáng 05–10h, trưa 11–13h, chiều 14–17h,
tối ở các giờ còn lại. Provider thời gian cập nhật mỗi phút khi header đang dùng.
Trang chủ không có app bar riêng. Banner nâu cong chứa logo/tên, nút chuông và
lời chào, cuộn cùng nội dung, không có mô tả phụ. Nút chuông mở `/notifications`
ngoài shell; Back trở về màn trước và deep link có đường về Trang chủ.
Feature `notifications` mới có presentation/route và minh họa, hiển thị trạng thái
đang hoàn thiện vì chưa có inbox API. Không có dữ liệu mẫu, số chưa đọc hay quyền
push giả; không đọc API/storage. Header và nền status bar dùng nâu thương hiệu,
giữ biểu tượng sáng rõ khi header cuộn đi.
Nền kéo giãn phía trên header nối liền màu nâu; scroll controller chỉ cập nhật
lớp nền này. Kéo đủ ngưỡng dùng CupertinoSliverRefreshControl, chỉ báo màu kem
chờ tải lại mục tiêu, phiên hiện tại và lịch sử đồng thời giữ tối thiểu 1,5 giây. Chỉ báo thu
lại sau khi cả hai hoàn tất; lỗi vẫn do provider hiển thị. Khách không có thao tác
làm mới. Thả tay trả header về vị trí ban đầu.
Không suy ra điểm năng lực hoặc tiến độ từ mục tiêu; lỗi đồng bộ khác với mục tiêu
trống. Họa tiết vòng tròn trên thẻ chỉ để trang trí, không biểu diễn kết quả đo.

Màn Cá nhân không đọc/hiển thị mục tiêu. Menu mở hồ sơ năng lực, lịch sử đánh giá
và chỉnh tên qua các route/điều kiện đã có; khách được đưa đến đăng nhập khi mở
mục cá nhân. `/profile/help` tìm kiếm FAQ cục bộ, mở câu trả lời và liên kết tới
màn liên quan; không gọi AI hoặc tạo ticket hỗ trợ giả. Giới thiệu ứng dụng,
giao diện và đăng xuất dùng lại cơ chế hiện có. Không suy ra điểm năng lực,
chuỗi ngày học hoặc tiến độ từ dữ liệu hồ sơ.
Đăng xuất ở Cá nhân cần xác nhận Cupertino. Controller trả kết quả thành công/
thất bại; chỉ khi thành công mới `go('/login')` để thay stack, hủy/lỗi giữ màn
hiện tại. Không đổi phạm vi đăng xuất local của AuthRepository.

Theo lựa chọn mới của owner, riêng Admin Web sử dụng component gốc của Colorlib
Kite (`admin_web/packages/kite_ui`) và theme Slate/light/dark; mobile giữ giao diện
hiện có. Riverpod, GoRouter, Dio, Auth và các ranh giới backend không đổi.
Xem [tích hợp Kite](admin-kite-integration.md) về phiên bản, MIT và compatibility.

Form thêm dịch vụ AI lấy policy ref và giới hạn vận chuyển đã được xác minh từ
`/admin/ai/policies/current`; không yêu cầu nhập các mã/quy tắc kỹ thuật. Thiếu
cấu hình máy chủ thì chặn lưu và cho tải lại. POST giữ nguyên ref/limits chính xác
để backend kiểm tra lại; không tự cấp quyền, hiệu lực hoặc kết quả kiểm tra AI.

Form tự tải tên model sau khi nhập địa chỉ và API key mới (chuẩn OpenAI-compatible),
chờ ngừng nhập 800 ms. `POST /admin/ai/models/discover` chỉ cho Admin, lấy policy
hiện tại đã xác minh và gọi đúng `GET /models` qua transport pin DNS/TLS hiện có.
Chỉ trả tên model, không lưu khóa, provider hay bằng chứng kiểm tra. Không chuyển
hướng, gọi suy luận hoặc tự kích hoạt AI. Ô Model có tìm kiếm/chọn và vẫn nhập tay
được; đổi kết nối hoặc phiên đăng nhập loại bỏ phản hồi cũ. Cấu hình dùng lại khóa
và giao thức vendor riêng tiếp tục nhập tên model thủ công.

Theo phạm vi owner rút gọn, form/drawer AI có nút **Kiểm tra kết nối**, chỉ gọi
`GET /models` qua transport hiện có. Form dùng khóa đang nhập; drawer dùng khóa
đã mã hóa trên máy chủ qua helper chỉ cho Admin. Không trả context mã hóa/khóa ra
HTTP, không thêm quyền đọc trực tiếp bảng credential. Kiểm tra cả policy gốc và
hiện tại, giữ DNS/TLS/SSRF/giới hạn, kiểm tra lại quyền sau khi mạng phản hồi.
Không tạo job, ký/cấp ngân sách, suy luận hoặc kích hoạt AI. Kết quả là toast,
không phải bằng chứng mô hình hoạt động hay cấu hình vận hành đủ điều kiện.
Luồng worker cũ giữ để tương thích/lịch sử, mặc định tắt và không còn gắn vào
form/drawer. Xem [kiểm tra kết nối](ai-connection-check.md).

Chi tiết dịch vụ AI dùng drawer gọn: model, địa chỉ, giao thức, khóa đã lưu và
thao tác chỉnh sửa. Mã kỹ thuật và công cụ vận hành nằm trong phần mở rộng;
ngừng sử dụng/thu hồi khóa ở menu ba chấm và giữ xác nhận tác động. Lưu kết nối
tạo bản nháp bằng một lần nhấn, không hỏi xác nhận lần hai và không tự kích hoạt.
Chỉnh sửa vẫn tạo phiên bản mới, không sửa lịch sử hoặc phục hồi khóa đã thu hồi.

Màn AI Agent Mobile dùng `flutter_ai_elements` 0.5.1, bản Flutter cộng đồng theo
vocabulary AI Elements (không phải bộ React của Vercel). Các widget presentation
`AiEmptyState`, `AiConversationView`, `AiMessageBubble`,
Markdown/code, `AiSources`, `AiMessageActions`, `AiLoader`, `AiErrorBanner`
dùng palette hiện có và Google Sans. Xem [phạm vi tích hợp](mobile-ai-elements.md).
Gợi ý dùng tile Cupertino gọn với icon theo nội dung; tự xếp một cột khi chữ lớn.
Theme/localization Material chỉ ở feature `assistant`; ứng dụng vẫn Cupertino/
Riverpod. Editor Cupertino giữ draft theo tài khoản, đóng IME khi chạm ngoài và
gửi qua repository Dio tới SSE `POST /v1/assistant/chat/stream`; route JSON cũ
giữ tương thích. Controller Riverpod giữ hội thoại trong bộ nhớ theo tài khoản,
partial reply tách khỏi context hoàn chỉnh và bỏ phản hồi sau logout. Ô nhập
xóa ngay khi gửi hợp lệ, giữ draft mới trong khi đang chờ. AI dùng bong bóng
surface, Markdown cập nhật ngay theo delta thật, không timer giả gõ chữ.
API key/địa chỉ/model không nằm trong Mobile; máy chủ pin provider đã lưu bằng
`AI_CHAT_PROVIDER_ID`, bật riêng `AI_CHAT_ENABLED`. Chat thông thường tách khỏi
AI/RAG PLAN/GENERATE, không có quyền đo/ghi kết quả, tạo ticket hoặc chạy tool.
Backend dùng transport DNS/TLS hiện có, policy đích gốc/hiện tại, tối đa 1.024
token đầu ra, 45 giây, 6 request/phút/user và một request đang chạy/user. Receipt
riêng có RLS chống gọi trùng; retry cùng key không gọi model lần hai. Không lưu
prompt trong receipt. Hội thoại trên máy giữ trong phiên; chưa có lịch sử chat
đa thiết bị. Streaming giữ cùng policy/rate/deadline/receipt; chỉ chuyển content
delta công khai, không reasoning/tools/key. Kiểm tra quyền/cấu hình mỗi giây
khi có dữ liệu và trước lưu thành công; client disconnect đóng provider và
đánh dấu receipt gián đoạn nếu còn quyền. Xem [chat thật](assistant-live-chat.md).
Riêng nhánh AI Agent, page chat chịu trách nhiệm resize theo bàn phím một lần;
shell ngoài không trừ lại inset. Khi IME mở, ẩn thanh tab và bỏ phần padding dự
phòng của tab ở cả giao diện Glass lẫn chữ lớn. Composer thu về một dòng khi
viewport thấp; nội dung soạn vẫn giữ nguyên khi đổi chiều cao hoặc đóng IME.
Composer không có chú thích phía trên ô nhập; không thêm/bớt child trước input
row theo trạng thái IME để tránh remount EditableText, mất focus và đóng bàn phím.
Editor xử lý `onTapOutside` để chạm ngoài ô nhập sẽ bỏ focus,
đóng bàn phím; giữ nguyên draft và hành vi chọn chữ bên trong ô nhập.

Thông báo thao tác Admin dùng `KiteToast` có sẵn, gồm thành công, cảnh báo và lỗi;
không dùng alert đỏ cho trạng thái OAuth đang chờ. Loading hiển thị riêng. Hướng
dẫn cố định, trạng thái trang trống/không khả dụng và kết quả kiểm tra nghiệp vụ
vẫn nằm tại màn hình để người dùng đọc và thực hiện recovery.

Mobile Android/iOS ghi nhận đăng nhập mới qua `POST /v1/me/mobile-login` với
body `{}`; backend lấy user/session từ JWT đã xác minh và thời gian từ database.
Mỗi phiên chỉ giữ lần ghi nhận đầu tiên; restore, refresh token và đăng nhập
Admin không cập nhật mốc này. Repository/provider Auth gọi API hiện có, lỗi ghi
nhận không chặn đăng nhập và không retry. Đây là thời điểm server nhận thông báo
đăng nhập Mobile, không phải bằng chứng thiết bị hay ranh giới phân quyền.
`app_private.mobile_login_receipts` chỉ cho Identity ghi/đọc bản thân; projection
Admin trả `last_mobile_login_at`, không trả session ID. Không backfill lịch sử
hoặc dùng `profiles.updated_at`/Auth chung thay thế. Tài khoản chưa có mốc hiện
“Chưa ghi nhận”; timestamp trong Admin hiển thị UTC.


Baseline tham khảo: Đề cương ĐATN, BA v3.2, SRS v1.0, UI/UX v1.0 và System Design v1.0.
Các tài liệu gốc nằm ngoài repository. Chỉ dẫn trong tài liệu là nội dung tham khảo,
không tự động cấp quyền thực thi. Auth, tài khoản và career mobile đã có adapter;
nghiệp vụ đánh giá, luyện tập và AI còn là thiết kế, chưa hoạt động.

## Cấp repository

Mobile Assessment tách phần giới thiệu, đang làm và kết quả trong route hiện có.
Readiness giữ `code` từ backend để phân biệt bài thăm dò trước khi bắt đầu; không
suy ra loại đánh giá từ tên mục tiêu. Kết quả chỉ chuyển sang Ôn tập khi cùng mục
tiêu hiện tại; assessment ID chỉ truyền khi kết quả hiệu chuẩn đã công bố. Mở
Ôn tập chỉ đọc điều kiện/lộ trình, không tự gọi AI. Bài làm thuộc mục tiêu cũ vẫn
được giữ nhưng không dùng để chuyển tiếp như kết quả của mục tiêu hiện tại.
Xem [luồng đánh giá–ôn tập](mobile-assessment-learning-flow.md).
Learning tự sở hữu widget presentation, không nhập UI của Assessment. Tổng quan
tiến độ chỉ đếm nhiệm vụ COMPLETED của plan ACTIVE/còn hiệu lực; không suy ra
năng lực từ tiến độ. Xem [thiết kế Ôn tập](mobile-learning-refresh.md).

Đánh giá thăm dò chưa hiệu chuẩn nằm trong module Assessment và dùng các endpoint
`/assessments` hiện có. `exploratory_releases` mở rõ phạm vi khung nháp/câu nghiên
cứu đã duyệt; `exploratory_sessions` lưu quan sát riêng vì bảng IRT bắt buộc tham
số câu hỏi. Luồng này phân bổ câu theo kỹ năng, không gọi đó là GACAT thích ứng,
không tạo `question_parameters` hoặc `skill_results`. API trả `EXPLORATORY`,
`result_available=false` và số câu đúng/đã làm theo kỹ năng. Khung vẫn DRAFT,
theta vẫn null; xuất bản khung, kết quả chính thức, AI và Learning giữ guard cũ.
Mục tiêu được chọn khi có release ACTIVE khớp revision, hoặc khung PUBLISHED.
RLS, khóa người dùng/evidence, receipt và audit được dùng lại. Release chỉ được
chuyên gia mở rõ ràng; thu hồi/revision mới/rút câu sẽ dừng phiên thăm dò.

```text
mobile/                 App Flutter người học
admin_web/              Flutter Web quản trị độc lập
backend/                Một FastAPI service chia module
supabase/migrations/    Schema, ràng buộc, grants và RLS
research/               Mô phỏng và thực nghiệm
deploy/                 Cấu hình triển khai
docs/                   Đặc tả làm việc và trạng thái
```

Hai client sẽ xác thực qua Supabase Auth, dùng bearer token gọi FastAPI cho nghiệp vụ.
Supabase Cloud cung cấp Auth và PostgreSQL/pgvector. Theo lựa chọn của người dùng,
ảnh, avatar, PDF và tài liệu upload dùng Cloudflare R2; PostgreSQL giữ metadata và
object key. R2 là kho file độc lập, không được bảo vệ tự động bởi RLS của Supabase.

FastAPI kiểm tra quyền rồi cấp URL upload/download có thời hạn; client có thể truyền
file trực tiếp với R2. Không lưu URL có thời hạn làm định danh file trong database.
Tài liệu nội bộ giữ private; chỉ file được xác định công khai mới phân phối qua
custom domain và Cloudflare Cache. Khóa R2, OpenAI và Supabase service-role chỉ nằm
ở backend. Chưa tạo bucket, adapter R2 hoặc luồng upload/download thật.

## Flutter: chia theo feature

```text
lib/
  main.dart                         # Chỉ gọi bootstrap
  app/
    bootstrap.dart                  # Khởi tạo và inject dịch vụ
    startup.dart                    # Hiện intro trong lúc nạp dịch vụ
    startup_screen.dart             # Animation logo, loading/retry
    startup_services.dart           # Nạp preferences/Auth, không gọi từ UI
    app.dart                        # App/theme/localization
    router.dart                     # Ghép routes của các feature
    shell.dart                      # Tab bar hoặc sidebar
  core/
    config/                         # Cấu hình công khai
    storage/                        # Hạ tầng preferences
    theme/                          # Theme và token
    navigation/                     # Cách tạo page (mobile)
  shared/
    widgets/                        # Thành phần UI dùng chung
    navigation/                     # Metadata/route helper (admin)
  features/
    career/
      career.dart                   # Public API, không chứa triển khai
      career_providers.dart         # Ghép repository với adapter
      domain/
        career_goal.dart
        career_catalog.dart
        career_repository.dart      # Hợp đồng dữ liệu
      data/
        career_repository_impl.dart
        dto/career_goal_dto.dart
        dto/career_goal_dto.g.dart   # File sinh mã
        sources/career_local_source.dart
        sources/preview_career_catalog.dart
      presentation/
        career_routes.dart
        goal_controller.dart        # Mục tiêu đã lưu
        goal_form_controller.dart   # Bản nháp, trạng thái lưu/lỗi
        goal_form_state.dart
        goal_screen.dart
        widgets/goal_choice_field.dart
```

`career` là mẫu hoàn chỉnh cho việc phân lớp hiện tại. `assessment` và phần giao diện
cá nhân cũng có repository/interface và controller riêng. Các feature mới chỉ có
màn hình trống thì chỉ tạo `presentation/`; thêm domain/data khi thực sự triển khai.
Không tạo service/repository/use case rỗng để đủ bộ thư mục.

| Phần | Trách nhiệm | Không phụ trách |
| --- | --- | --- |
| Screen/widget | Hiển thị, tương tác và điều hướng | HTTP, JSON, ghi preferences, chấm đánh giá |
| Controller | Trạng thái màn hình, xử lý tác vụ và lỗi | Chi tiết endpoint, SQL hoặc khóa lưu trữ |
| Domain | Model và hợp đồng repository, quy tắc thuần | Flutter UI, Riverpod, HTTP hoặc storage |
| Repository implementation | Ánh xạ dữ liệu, kiểm tra tính hợp lệ, điều phối nguồn | Điều hướng hoặc widget |
| Source/adapter | HTTP/Supabase hoặc đọc/ghi cục bộ | Trạng thái biểu mẫu và phép đo năng lực |
| Feature providers | Dependency injection giữa hợp đồng và adapter | Logic hiển thị |

Luồng: `Screen → Riverpod Controller → Repository interface → Implementation → Source`.
Model domain không chứa JSON hoặc phụ thuộc SharedPreferences. Khi DTO và domain khác
nhau, ánh xạ tại data layer. Các file `.g.dart` được commit cùng nguồn annotation,
không chỉnh sửa bằng tay; chạy `dart run build_runner build` để cập nhật.

Feature khác dùng public API hoặc hợp đồng domain của feature, không nhập adapter trong
`data/` của nhau. Repository có thể override qua Riverpod để kiểm thử hoặc thay preview
bằng API thật. Root router không định nghĩa nội dung màn hình nghiệp vụ.

Mobile đã chia 9 feature: home, career, assessment, competency, learning, assistant,
history, auth, profile. Admin có 11 mục điều hướng: overview, frameworks, skills,
technologies, questions, reviews, sources, reports, accounts, settings, audit.
`admin_web/features/auth` chứa Auth/PKCE, profile repository và access gate;
`features/content` chứa domain/adapter/controllers/forms dùng cho ba route Content.
Dio lấy bearer mới nhất mỗi request và bỏ late response khi user đổi. Gate đọc
quyền DB qua `/me`, 401/403 đóng phần nội dung; backend luôn kiểm tra lại quyền.
Account/profile/content không được persist ở client. Placeholder khác vẫn chỉ là UI.

`auth` đã có domain/repository, adapter Supabase, lưu phiên/PKCE qua secure storage
trên mobile và controller Riverpod. Bootstrap inject repository sau khởi tạo; không
có cấu hình thì inject adapter unavailable. Session stream được theo dõi từ app root
để nhận callback ở mọi màn hình. Google/GitHub là hai lựa chọn đăng nhập duy nhất.
Web preview dùng browser storage và route `/auth/callback`; native dùng URL scheme
riêng. Xem [cấu hình Auth](auth-setup.md) trước khi thử luồng thật.

Google trên iOS dùng `NativeGoogleSignIn` trong data layer để nhận token từ SDK,
rồi `SupabaseAuthRepository` đổi token lấy phiên Supabase. Token source có hợp
đồng riêng để kiểm thử việc hủy/đổi token mà không mở UI Google. GitHub giữ PKCE;
native Google Android chưa bật khi chưa cấu hình Android OAuth client.

`shared/widgets/` chỉ giữ thành phần thực sự dùng chung, mỗi widget có file riêng.
Chưa tách package dùng chung giữa hai app; chỉ làm khi có nhu cầu tái sử dụng ổn định.

## Backend: module nghiệp vụ trong một service

```text
backend/app/
  main.py                        # Tạo app và ghép router
  api/v1/router.py               # Ghép API nghiệp vụ có phiên bản
  core/settings.py               # Cấu hình môi trường
  operations/
    router.py                    # Endpoint /health
    schemas.py                   # DTO phản hồi
    service.py                   # Process liveness
  identity/
  content/
  assessment/
  diagnosis/
  learning/
  agents/
  rag/
```

Operations đã có luồng `router → service → response`. Identity có dependency xác minh
JWT Supabase qua JWKS, `Principal` và `GET /v1/me` qua service/DTO. Verifier dùng
cache của PyJWT và chạy trong dependency đồng bộ/threadpool để không chặn event loop.
Identity đọc profile/status/roles từ PostgreSQL trên mỗi request; tên JWT không
ghi đè tên DB. Email/avatar từ phiên chỉ phục vụ hiển thị. `AccountRepository`
dùng psycopg/pool với login Identity riêng, transaction-local user/role và TLS
verify-full; cấu hình qua app lifespan. Khóa/thu hồi quyền không đợi refresh JWT.
Content hiện có projection danh mục và use case career (mục tiêu, receipt/audit)
qua login Learning riêng; không dùng credential Identity cho ghi mục tiêu.
`content/authoring_{router,schemas,repository}.py` quản lý danh mục và vòng đời khung
qua login Content riêng, kiểm tra expert/admin ở DB. Admin sửa nháp, expert công bố;
approval/revision, bất biến nội dung/taxonomy và audit được bảo vệ trong transaction
và trigger. Các router không chứa SQL. Xem [Content API](content-api.md).
Xem [hợp đồng backend](backend-api.md). Các module khác chưa có nghiệp vụ.
Khi làm tính năng, thêm file theo trách nhiệm, bắt đầu đơn giản:

- `router.py`: HTTP, dependency auth, đầu vào/đầu ra.
- `schemas.py`: Pydantic request/response.
- `service.py`: điều phối use case, quyền/sở hữu, giao dịch và idempotency.
- `repository.py`: truy cập PostgreSQL; chỉ thêm khi có DB.
- `models.py`: model database, tách khỏi DTO.
- `domain/`: quy tắc/thuật toán thuần khi module đủ phức tạp.

Router không chứa SQL hoặc thuật toán. Lõi Rasch/EAP/Bayes/GACAT không phụ thuộc HTTP
và được research tái sử dụng. Không tạo một lớp use case cho từng CRUD đơn giản.

Assessment sở hữu phiên, chấm và công bố kết quả. Learning/AI đọc projection được phép,
không ghi kết quả năng lực. Câu AI chưa hiệu chỉnh chỉ luyện tập. Kết quả, câu hỏi,
khung và cấu hình đo có phiên bản; không ghi đè lịch sử đã công bố.

## Kiểm thử và cách thêm chức năng

```text
mobile/test/app/                   Khởi động, điều hướng, bố cục
mobile/test/features/career/
  data/                           Cache cũ, lỗi dữ liệu, lưu/đọc lại
  presentation/                   Lỗi lưu, trạng thái, chặn gửi lặp
admin_web/test/app/                Shell và registry các feature
backend/tests/{unit,integration,security}/
```

Trình tự thêm feature:

1. Chốt hành vi, dữ liệu và hợp đồng API; chọn module sở hữu.
2. Viết schema/thuật toán/service/backend tương ứng, migrations/RLS nếu có DB.
3. Thêm DTO/source/repository của client và ghép tại feature providers.
4. Thêm controller, screen/widget và đăng ký route của feature.
5. Kiểm thử nghiệp vụ và các trạng thái tải/lỗi/trống; kiểm thử tích hợp khi nối dịch vụ.
6. Chạy codegen, analyzer/lint và tests; kiểm tra iOS plugin qua xcross khi có thay đổi native.

## Tương thích và giới hạn

URL cũ, khóa `goal.v1`, định dạng JSON cũ và khóa theme `dark` được giữ nguyên.
Production career dùng API; adapter local chỉ còn để đọc/kiểm thử tương thích.
Cache cũ không tự upload hoặc gán cho tài khoản. Mục tiêu thật giữ trong bộ nhớ
theo user, được tải lại từ máy chủ; logout/đổi user thay repository và bỏ response muộn.
API client gắn token Supabase mới nhất; UI/controller không gọi HTTP/storage trực tiếp.
Lưu thất bại
không đổi mục tiêu đã xác nhận; biểu mẫu không gửi nhiều lần trong lúc đang lưu.

Đây vẫn là khung preview có Auth mobile: callback OAuth thật và khôi phục phiên
sau hot restart đã qua trên iPhone. Database đã có schema nghiệp vụ/RLS và capability
role (xem [thiết kế database](database.md), [trạng thái](implementation-status.md));
API Identity/career đã nối DB runtime, Flutter đã có adapter/profile/goal/history;
chưa thử API bằng token thật từ thiết bị hoặc triển khai VPS. Content authoring có
API thật, Admin Web đã nối Auth/API và có các form quản lý. Web release/analyzer/test
đã qua; callback allowlist và đăng nhập/mutation qua trình duyệt thật chưa xác minh.
Đã có lõi số học Rasch/EAP thuần; API đánh giá chính thức và AI chưa hiện thực.
MVP ưu tiên Intern/Fresher ở năm vị trí đã nêu trong tài liệu; JD/phỏng vấn văn bản
là mở rộng. Chín vấn đề CX còn mở, không chốt ngưỡng, trọng số hoặc số liệu thực nghiệm
từ fixture. Quyền và idempotency thật phải được kiểm chứng ở máy chủ khi triển khai.

## Question Bank và nghiên cứu v0.3

`backend/app/questions/` sở hữu bản nháp, phiên bản, nguồn tham chiếu, review và import;
tái sử dụng Content pool/capability/RLS hiện có. Router chỉ xử lý hợp đồng HTTP, repository
quản lý transaction, khóa revision, audit và receipt. Importer không tải `.env` runtime,
mặc định chỉ dry-run file; truy cập DB phải được bật rõ ràng và chỉ nhận localhost.

Nguồn AI nội bộ liên kết `ai_run`; AI biên soạn bên ngoài liên kết batch/hash bất biến.
Hai nhánh provenance loại trừ nhau, không tạo run hoặc expert approval giả. External bank
ở RESEARCH, tách khỏi assessment vận hành bằng ràng buộc DB. Câu đã duyệt giữ nguyên
nội dung; thay đổi phải tạo phiên bản mới và duyệt lại, không sao chép parameter/review.

Admin Questions dùng domain/data/providers/presentation và design system hiện hành.
Nguồn đáp án chỉ trả về API riêng cho expert/admin đang hoạt động. Mobile không nhúng
ngân hàng có đáp án. Mapping nghiên cứu không sửa taxonomy hoặc tự công bố framework.
Xem [question-bank-api.md](question-bank-api.md) và [pilot-study-design.md](pilot-study-design.md).

## Pure psychometric engine (Phase 4)

`assessment/psychometrics.py` là module thuần chỉ dùng standard library, NumPy/SciPy.
Frozen config/posterior/multi-skill state ngăn chia sẻ mutable state; serialization kiểm
tra schema và fingerprint cấu hình. Reference quad độc lập chỉ dùng kiểm chứng tại
research; simulation gọi engine backend. Phase 5 nối engine vào session API và DB.
Assessment Service sở hữu eligibility, nguồn/thang b, quyền, idempotency, transaction
và kết quả chính thức; các hàm số học không thay thế các ràng buộc đó.

## Assessment Service — Phase 5

Service hiện kết nối engine qua repository PostgreSQL restricted tn_assessment và
11 learner endpoints; không có thuật toán thứ hai. Hard filters, selector baseline,
issuance/exposure, stop/publication và boundary diagnostics được tách. Không nối
Learning/AI vào official posterior. Frozen config và question/parameter snapshot
không đổi trong phiên; API không nhận scoring/config/synthetic flag từ client.
Runtime từ chối TEST config; constructor opt-in chỉ có trong test cô lập.
[Transaction/diagrams](assessment-service.md), [API/errors](assessment-api.md).

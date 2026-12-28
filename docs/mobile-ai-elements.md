# AI Elements trong Mobile

Thư viện: [`flutter_ai_elements` 0.5.1](https://pub.dev/packages/flutter_ai_elements),
bản Flutter cộng đồng, BSD-3-Clause. Không phải package React do Vercel phát hành.
Giữ phiên bản cố định trong pubspec/lock; giấy phép dependency được Flutter đóng
gói trong notices. Không sao chép hoặc sửa source thư viện.

| Thành phần | Sử dụng |
| --- | --- |
| `AiEmptyState` + tile Cupertino | Lời chào và gợi ý có icon, chỉ điền draft khi chạm |
| `AiConversationView`, `AiMessageBubble` | Danh sách nhận message qua props, không tự tải |
| `AiResponse`, `AiCodeBlock` | Markdown/code và sao chép code của thư viện |
| `AiSources` | Nguồn được truyền vào, không tự tra cứu/xác minh nguồn |
| `AiMessageActions` | Sao chép câu trả lời đã hoàn tất |
| `AiLoader`, `AiErrorBanner` | Chỉ xuất hiện theo trạng thái/callback được truyền vào |

Màn runtime nhận message từ controller/repository chat thật; không có dữ liệu
hội thoại mẫu. Khi gửi, hiện tin người dùng và loader; chỉ tạo message assistant
sau phản hồi backend thật. Draft giữ khi lỗi, chỉ xóa nếu còn khớp nội dung đã
gửi thành công. Retry khi mất phản hồi dùng lại request ID. Logout xóa hội thoại
và bỏ phản hồi đến muộn. Chat hiện trả trọn câu trả lời, chưa stream token,
không có RAG citations thật, lịch sử đa thiết bị, đánh giá phản hồi hoặc voice.
Các trạng thái đó được xem bằng fixture synthetic trong widget tests; không có
chế độ giả phản hồi ẩn trong app.

Gợi ý dùng tile Cupertino thay grid `AiSuggestions` gốc vì API 0.5.1 không có
slot icon/layout tùy biến. Giữ nội dung prompt, màu theme và tự xếp một cột trên
màn hẹp/chữ lớn; không patch source thư viện.

`AiComposer` 0.5.1 xóa controller ngay khi submit và chỉ có `enabled` chung cho
cả editor/gửi. Vì cần giữ soạn nháp trong khi chưa gửi được, editor dùng
`CupertinoTextField`, nút gửi riêng và loader, không patch package hoặc giả callback.
Receipt server có RLS/idempotency, repository chỉ gọi backend, không giữ key model.

Theme/l10n SDK Material nằm riêng trong `AssistantElementsTheme`. Flutter SDK
hiện tại deprecated SDK Material; tuy nhiên package 0.5.1 dùng lớp đó, không
tương thích `ThemeExtension` của fork `material_ui`. Chỉ import/đăng ký locale
ở scope này có compatibility ignore cụ thể. App vẫn dùng Cupertino và Google
Sans; code dùng font monospace hệ thống. `uses-material-design` chỉ đóng gói
glyph Material Icons cần cho các component, không đổi UI root.

Chỉ hiển thị nội dung công khai user/assistant. Không render system messages,
reasoning, raw tool payload, attachment hoặc unknown data part. Nguồn chỉ nhận
HTTP(S), không tải favicon, mở URL chỉ qua callback chủ động; không thể coi
nguồn do UI hiển thị là bằng chứng RAG đã kiểm chứng.

Kiểm tra giữ cùng EditableTextState/focus/draft khi IME đổi chiều cao, đóng/mở,
chạm ngoài và chữ lớn. Component preview sáng/tối dùng fixture `example.test`;
font monospace Windows chỉ được đọc khi xuất preview local, không tái phân phối.
Ảnh/output/debug log không vào Git. Không có thay đổi backend, gateway, model,
quyền provider, quota, database hoặc kết quả đánh giá năng lực.

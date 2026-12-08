# Thư viện nền tảng

Đã thêm dependency và khóa phiên bản cho nhóm API, Auth và model dữ liệu. Chưa
khởi tạo Supabase, gọi API hoặc thay đổi cách lưu phiên trong ứng dụng.

| Nhóm | Thư viện | Phiên bản đang khóa | Phạm vi |
| --- | --- | --- | --- |
| HTTP | `dio` | 5.11.1 | Mobile và Admin Web |
| Auth/Storage | `supabase_flutter` | 2.18.3 | Mobile và Admin Web |
| Lưu phiên mobile | `flutter_secure_storage` | 11.2.0 | Mobile |
| Model bất biến | `freezed_annotation` / `freezed` | 3.1.0 / 4.0.3 | Hai app; generator là dev dependency |
| JSON DTO | `json_annotation` / `json_serializable` | 4.12.0 / 6.15.2 | Hai app; generator là dev dependency |
| Sinh mã | `build_runner` | 2.17.1 | Dev dependency của hai app |

Các dependency Riverpod, GoRouter, Cupertino UI và tùy chọn giao diện tiếp tục được giữ.
Chưa thêm thư viện biểu đồ, Markdown, chọn file hoặc cache ảnh.

## Quy ước dùng khi tích hợp

- `supabase_flutter` phụ trách Auth và Storage. Ảnh/tài liệu upload lưu ngoài ở
  Supabase Storage; database giữ metadata/object key.
- `dio` gọi FastAPI qua Repository, cấu hình timeout và bearer token tập trung.
  Các lệnh ghi câu trả lời phải tuân theo idempotency của backend trước khi retry.
- Mobile sẽ nối `flutter_secure_storage` qua adapter lưu phiên của Supabase.
  Chỉ cài dependency chưa thay thế cơ chế lưu phiên mặc định. Web có chính sách
  lưu phiên riêng; chưa thiết lập ở bước này.
- `shared_preferences` tiếp tục dùng cho tùy chọn giao diện và dữ liệu preview.
- Freezed/JSON generator dành cho DTO và trạng thái khi hiện thực API. Hiện chưa
  có API nghiệp vụ thật. `CareerGoalDto` đã dùng JSON generator cho cache mục tiêu
  preview; domain model không phụ thuộc JSON hoặc SharedPreferences.
- Khóa OpenAI và Supabase service-role chỉ nằm ở backend.

Từ thư mục của từng app, sinh mã bằng:

```powershell
dart run build_runner build
```

Trên máy đang dùng bộ portable, nạp `E:\DATN\xcross\portable-env.ps1` trước các
lệnh Dart/Flutter. CI chạy bộ sinh mã trước analyzer và widget tests.

## Kiểm tra SwiftPM cho xcross

Đã kiểm tra metadata của bộ dependency mobile sau `pub get`:

| Plugin iOS | Kiểu tích hợp được tìm thấy |
| --- | --- |
| `app_links` | Native, có `Package.swift` |
| `flutter_secure_storage_darwin` | Native, có `Package.swift` |
| `shared_preferences_foundation` | Native, có `Package.swift` |
| `url_launcher_ios` | Native, có `Package.swift` |
| `path_provider_foundation` | Dart plugin / FFI, không có bước build native plugin |

Đây là kiểm tra manifest và dependency graph, chưa chứng minh build/ký/chạy iOS
thành công. Cần kiểm tra riêng lưu phiên Keychain, callback đăng nhập/deep link và
FFI trên iPhone khi triển khai Auth. Chưa chạy iOS build hoặc cài app ở bước này.

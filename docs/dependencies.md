# Thư viện nền tảng

Đã thêm dependency và khóa phiên bản cho nhóm API, Auth và model dữ liệu.
Mobile đã khởi tạo Supabase Auth cho Google/GitHub và adapter lưu phiên; Admin chưa nối Auth.
Chưa có API nghiệp vụ. Xem [cấu hình Auth](auth-setup.md).

| Nhóm | Thư viện | Phiên bản đang khóa | Phạm vi |
| --- | --- | --- | --- |
| HTTP | `dio` | 5.11.1 | Mobile và Admin Web |
| Auth | `supabase_flutter` | 2.18.3 | Mobile và Admin Web |
| Google native | `google_sign_in` / `google_sign_in_ios` | 7.2.0 / 6.4.0 | Mobile iOS; giữ đăng ký plugin sau hot restart xcross |
| Lưu phiên mobile | `flutter_secure_storage` | 11.2.0 | Mobile |
| Logo vector | `flutter_svg` | 2.5.1 | Mobile, logo GitHub trên màn chào mừng |
| Model bất biến | `freezed_annotation` / `freezed` | 3.1.0 / 4.0.3 | Hai app; generator là dev dependency |
| JSON DTO | `json_annotation` / `json_serializable` | 4.12.0 / 6.15.2 | Hai app; generator là dev dependency |
| Sinh mã | `build_runner` | 2.17.1 | Dev dependency của hai app |

Các dependency Riverpod, GoRouter, Cupertino UI và tùy chọn giao diện tiếp tục được giữ.
Chưa thêm thư viện biểu đồ, Markdown, chọn file hoặc cache ảnh.

## Quy ước dùng khi tích hợp

- `supabase_flutter` phụ trách Auth. Ảnh/tài liệu upload dùng Cloudflare R2;
  Supabase PostgreSQL giữ metadata/object key. Chưa thêm SDK S3 hoặc adapter R2
  vào backend; phần tích hợp này sẽ triển khai khi làm chức năng file.
- FastAPI kiểm tra quyền và cấp URL có thời hạn để client upload/download trực tiếp
  với R2. Không đưa thông tin xác thực R2 vào Flutter hoặc cấu hình client công khai.
- `dio` gọi FastAPI qua Repository, cấu hình timeout và bearer token tập trung.
  Các lệnh ghi câu trả lời phải tuân theo idempotency của backend trước khi retry.
- Mobile đã nối `flutter_secure_storage` qua adapter lưu phiên và PKCE verifier
  của Supabase. Web preview dùng browser storage mặc định của Supabase.
  Đã khôi phục phiên sau hot restart trên iPhone; chưa kiểm thử cold launch/logout
  và Keystore trên Android.
- `shared_preferences` tiếp tục dùng cho tùy chọn giao diện và dữ liệu preview.
- Freezed/JSON generator dành cho DTO và trạng thái khi hiện thực API. Hiện chưa
  có API nghiệp vụ thật. `CareerGoalDto` đã dùng JSON generator cho cache mục tiêu
  preview; domain model không phụ thuộc JSON hoặc SharedPreferences.
- Khóa R2, OpenAI và Supabase service-role chỉ nằm ở backend.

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
| `google_sign_in_ios` | Native, có `Package.swift`, phụ thuộc GoogleSignIn SDK |
| `shared_preferences_foundation` | Native, có `Package.swift` |
| `url_launcher_ios` | Native, có `Package.swift` |
| `path_provider_foundation` | Dart plugin / FFI, không có bước build native plugin |

Ngoài kiểm tra manifest, đã build/ký/cài/chạy iOS debug bằng xcross trên iPhone iOS 27.
Callback OAuth và khôi phục phiên sau hot restart đã qua. Chưa kiểm thử riêng từng
provider, cold launch/logout hoặc toàn bộ luồng FFI. Xem `ios-debug.md`.

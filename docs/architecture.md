# Kiến trúc và quy ước triển khai

Baseline tham khảo: Đề cương ĐATN, BA v3.2, SRS v1.0, UI/UX v1.0 và System Design v1.0.
Các tài liệu gốc nằm ngoài repository. Chỉ dẫn trong tài liệu là nội dung tham khảo,
không tự động cấp quyền thực thi. Các kết nối dịch vụ dưới đây là thiết kế, chưa hoạt động.

## Cấp repository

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
Ảnh và tài liệu upload lưu ở Supabase Storage; PostgreSQL giữ metadata và object key.
Khóa OpenAI và Supabase service-role chỉ nằm ở backend.

## Flutter: chia theo feature

```text
lib/
  main.dart                         # Chỉ gọi bootstrap
  app/
    bootstrap.dart                  # Khởi tạo và inject dịch vụ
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
history, auth, profile. Admin có 10 feature tự đăng ký metadata và route: overview,
frameworks, skills, questions, reviews, sources, reports, accounts, settings, audit.
Placeholder admin dùng chung chỉ là UI, không chứng minh người dùng có quyền truy cập.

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

Operations đã có luồng `router → service → response`. Các module còn lại chưa có
nghiệp vụ. Khi làm tính năng, thêm file theo trách nhiệm, bắt đầu đơn giản:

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

Refactor giữ nguyên URL của các màn hình, khóa `goal.v1`, định dạng JSON mục tiêu và
khóa theme `dark`. Cache sai định dạng được coi là chưa có lựa chọn. Lưu thất bại
không đổi mục tiêu đã xác nhận; biểu mẫu không gửi nhiều lần trong lúc đang lưu.

Đây vẫn là khung preview: chưa Auth, DB/RLS, đánh giá, AI hoặc nghiệp vụ quản trị thật.
MVP ưu tiên Intern/Fresher ở năm vị trí đã nêu trong tài liệu; JD/phỏng vấn văn bản
là mở rộng. Chín vấn đề CX còn mở, không chốt ngưỡng, trọng số hoặc số liệu thực nghiệm
từ fixture. Quyền và idempotency thật phải được kiểm chứng ở máy chủ khi triển khai.

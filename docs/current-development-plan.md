# Kế hoạch phát triển hiện hành — IterPrep

Chốt ngày 17/12/2026 theo yêu cầu người dùng, dựa trên bản rà soát
product-acceptance-readiness.md và runtime-readiness.md. Ưu tiên các đoạn người
dùng thao tác được, không mở lại một đợt rà soát kiến trúc.

## M1: Đăng nhập và lưu mục tiêu — IN_PROGRESS

Một tài khoản thử dùng Auth thật trên Android emulator, kết nối backend phát
triển, tải đúng /v1/me và danh mục, chọn/lưu mục tiêu, đóng hẳn và mở lại app
vẫn đọc đúng mục tiêu từ backend. Nghiệm thu phải có thao tác thiết bị thật/
emulator, bằng chứng danh tính xuyên request và kiểm thử/CI bắt buộc.

Dùng checkout codex/m1-auth-goal, backend port8017 và PostgreSQL loopback riêng.
Giữ Riverpod/GoRouter/Dio, các repository, endpoint và màn hình đã có.
Không thay database Cloud có dữ liệu, không copy DSN Cloud, không triển khai
VPS/CD/R2, không gọi AI trả phí, không đổi publication/scoring/RLS/TLS guards,
không merge main. Các gate Cloud/migration/phát hành vẫn độc lập và giữ nguyên.

## Trạng thái

- Source nền: main `457602f`; main và worktree Gemini được giữ nguyên.
- M1 chức năng: PASS trên Pixel API33, ngày 17/12/2026. Người dùng đăng nhập
  Google thật, lưu Backend Developer / Intern / Python (DEV ONLY), xem hồ sơ,
  đóng hẳn và mở lại vẫn đúng mục tiêu.
- Backend xác minh cùng subject ở các request; đọc lại DB qua login Identity /
  Learning bị giới hạn xác nhận hồ sơ ACTIVE và đúng một mục tiêu hiện hành.
- CI cho thay đổi M1: PENDING, chưa được chốt hoàn tất mốc hoặc merge.
- Cách chạy và bằng chứng: [Nghiệm thu M1](m1-development-acceptance.md).

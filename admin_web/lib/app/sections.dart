class AdminSection {
  const AdminSection(this.path, this.title, this.group, this.description);
  final String path, title, group, description;
}

const adminSections = [
  AdminSection(
    '/overview',
    'Tổng quan',
    'Admin',
    'Trạng thái dịch vụ và thống kê tổng hợp sẽ xuất hiện khi có dữ liệu thực.',
  ),
  AdminSection(
    '/frameworks',
    'Khung năng lực',
    'Content Expert',
    'Quản lý phiên bản khung theo vị trí, cấp độ, công nghệ và kỹ năng.',
  ),
  AdminSection(
    '/skills',
    'Kỹ năng',
    'Content Expert',
    'Danh mục kỹ năng dùng chung và quan hệ kiến thức tiên quyết.',
  ),
  AdminSection(
    '/questions',
    'Ngân hàng câu hỏi',
    'Content Expert',
    'Soạn câu hỏi, nguồn tham khảo, phiên bản và tham số đo.',
  ),
  AdminSection(
    '/reviews',
    'Kiểm duyệt',
    'Content Expert',
    'Duyệt nội dung và kiểm tra điều kiện đánh giá là hai bước riêng.',
  ),
  AdminSection(
    '/sources',
    'Nguồn tri thức',
    'Content Expert',
    'Quản lý tài liệu, quyền sử dụng, phiên bản và trạng thái chỉ mục.',
  ),
  AdminSection(
    '/reports',
    'Phản ánh',
    'Content Expert',
    'Theo dõi phản ánh gắn với phiên bản câu hỏi và nhật ký xử lý.',
  ),
  AdminSection(
    '/accounts',
    'Tài khoản và quyền',
    'Admin',
    'Cấp hoặc thu hồi quyền có kiểm tra máy chủ và nhật ký.',
  ),
  AdminSection(
    '/settings',
    'Cấu hình',
    'Admin',
    'Quản lý phiên bản cấu hình vận hành và đo lường được phép.',
  ),
  AdminSection(
    '/audit',
    'Nhật ký',
    'Admin',
    'Theo dõi hành động nghiệp vụ trong phạm vi quyền được cấp.',
  ),
];

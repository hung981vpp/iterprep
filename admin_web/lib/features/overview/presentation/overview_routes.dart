import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const overviewSection = AdminSection(
  '/overview',
  'Tổng quan',
  'Admin',
  'Trạng thái dịch vụ và thống kê tổng hợp sẽ xuất hiện khi có dữ liệu thực.',
);
GoRoute overviewRoute() => sectionRoute(overviewSection);

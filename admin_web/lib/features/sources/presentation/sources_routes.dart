import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const sourcesSection = AdminSection(
  '/sources',
  'Nguồn tri thức',
  'Content Expert',
  'Quản lý tài liệu, quyền sử dụng, phiên bản và trạng thái chỉ mục.',
);
GoRoute sourcesRoute() => sectionRoute(sourcesSection);

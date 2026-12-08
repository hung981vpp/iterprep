import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const reportsSection = AdminSection(
  '/reports',
  'Phản ánh',
  'Content Expert',
  'Theo dõi phản ánh gắn với phiên bản câu hỏi và nhật ký xử lý.',
);
GoRoute reportsRoute() => sectionRoute(reportsSection);

import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const settingsSection = AdminSection(
  '/settings',
  'Cấu hình',
  'Admin',
  'Quản lý phiên bản cấu hình vận hành và đo lường được phép.',
);
GoRoute settingsRoute() => sectionRoute(settingsSection);

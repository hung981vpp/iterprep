import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const accountsSection = AdminSection(
  '/accounts',
  'Tài khoản và quyền',
  'Admin',
  'Cấp hoặc thu hồi quyền có kiểm tra máy chủ và nhật ký.',
);
GoRoute accountsRoute() => sectionRoute(accountsSection);

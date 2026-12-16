import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../console/presentation/console_screen.dart';

const accountsSection = AdminSection(
  '/accounts',
  'Tài khoản và quyền',
  'Admin',
  'Cấp hoặc thu hồi quyền có kiểm tra máy chủ và nhật ký.',
);
GoRoute accountsRoute() => GoRoute(
  path: '/accounts',
  builder: (context, state) => const ConsoleScreen(section: 'accounts'),
);

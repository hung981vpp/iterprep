import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../console/presentation/console_screen.dart';

const overviewSection = AdminSection(
  '/overview',
  'Tổng quan',
  'Admin',
  'Trạng thái dịch vụ và thống kê tổng hợp sẽ xuất hiện khi có dữ liệu thực.',
);
GoRoute overviewRoute() => GoRoute(
  path: '/overview',
  builder: (context, state) => const ConsoleScreen(section: 'overview'),
  routes: [
    GoRoute(
      path: 'imports',
      builder: (context, state) => const ConsoleScreen(section: 'imports'),
    ),
  ],
);

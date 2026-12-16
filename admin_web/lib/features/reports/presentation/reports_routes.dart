import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../console/presentation/console_screen.dart';

const reportsSection = AdminSection(
  '/reports',
  'Phản ánh',
  'Content Expert',
  'Theo dõi phản ánh gắn với phiên bản câu hỏi và nhật ký xử lý.',
);
GoRoute reportsRoute() => GoRoute(
  path: '/reports',
  builder: (context, state) => const ConsoleScreen(section: 'reports'),
);

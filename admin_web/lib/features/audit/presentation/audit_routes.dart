import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../console/presentation/console_screen.dart';

const auditSection = AdminSection(
  '/audit',
  'Nhật ký',
  'Admin',
  'Theo dõi hành động nghiệp vụ trong phạm vi quyền được cấp.',
);
GoRoute auditRoute() => GoRoute(
  path: '/audit',
  builder: (context, state) => const ConsoleScreen(section: 'audit'),
);

import '../../console/presentation/source_editor.dart';

import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../console/presentation/console_screen.dart';

const sourcesSection = AdminSection(
  '/sources',
  'Nguồn tri thức',
  'Content Expert',
  'Quản lý tài liệu, quyền sử dụng, phiên bản và trạng thái chỉ mục.',
);
GoRoute sourcesRoute() => GoRoute(
  path: '/sources',
  builder: (context, state) => const ConsoleScreen(section: 'sources'),
  routes: [
    GoRoute(path: 'new', builder: (context, state) => const SourceEditor()),
  ],
);

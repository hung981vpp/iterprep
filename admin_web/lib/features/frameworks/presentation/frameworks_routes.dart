import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../content/presentation/frameworks_screen.dart';
import '../../content/presentation/framework_create_screen.dart';
import '../../content/presentation/framework_detail_screen.dart';

const frameworksSection = AdminSection(
  '/frameworks',
  'Khung năng lực',
  'Content Expert',
  'Quản lý phiên bản khung theo vị trí, cấp độ, công nghệ và kỹ năng.',
);
GoRoute frameworksRoute() => GoRoute(
  path: '/frameworks',
  builder: (c, s) => const FrameworksScreen(),
  routes: [
    GoRoute(path: 'new', builder: (c, s) => const FrameworkCreateScreen()),
    GoRoute(
      path: ':id',
      builder: (c, s) => FrameworkDetailScreen(id: s.pathParameters['id']!),
    ),
  ],
);

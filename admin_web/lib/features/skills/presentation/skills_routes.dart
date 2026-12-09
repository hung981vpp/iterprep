import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../content/domain/content_models.dart';
import '../../content/presentation/catalog_screen.dart';

const skillsSection = AdminSection(
  '/skills',
  'Kỹ năng',
  'Content Expert',
  'Danh mục kỹ năng dùng chung và quan hệ kiến thức tiên quyết.',
);
GoRoute skillsRoute() => GoRoute(
  path: '/skills',
  builder: (c, s) => const CatalogScreen(kind: CatalogKind.skill),
  routes: [
    GoRoute(
      path: 'new',
      builder: (c, s) => const CatalogEditorScreen(kind: CatalogKind.skill),
    ),
    GoRoute(
      path: ':id',
      builder: (c, s) => CatalogEditorScreen(
        kind: CatalogKind.skill,
        id: s.pathParameters['id'],
      ),
    ),
  ],
);

import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../content/domain/content_models.dart';
import '../../content/presentation/catalog_screen.dart';

const technologiesSection = AdminSection(
  '/technologies',
  'Công nghệ',
  'Content Expert',
  'Danh mục công nghệ cho khung năng lực.',
);
GoRoute technologiesRoute() => GoRoute(
  path: '/technologies',
  builder: (c, s) => const CatalogScreen(kind: CatalogKind.technology),
  routes: [
    GoRoute(
      path: 'new',
      builder: (c, s) =>
          const CatalogEditorScreen(kind: CatalogKind.technology),
    ),
    GoRoute(
      path: ':id',
      builder: (c, s) => CatalogEditorScreen(
        kind: CatalogKind.technology,
        id: s.pathParameters['id'],
      ),
    ),
  ],
);

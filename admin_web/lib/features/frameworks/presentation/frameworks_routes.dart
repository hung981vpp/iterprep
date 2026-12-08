import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const frameworksSection = AdminSection(
  '/frameworks',
  'Khung năng lực',
  'Content Expert',
  'Quản lý phiên bản khung theo vị trí, cấp độ, công nghệ và kỹ năng.',
);
GoRoute frameworksRoute() => sectionRoute(frameworksSection);

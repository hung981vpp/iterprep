import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const skillsSection = AdminSection(
  '/skills',
  'Kỹ năng',
  'Content Expert',
  'Danh mục kỹ năng dùng chung và quan hệ kiến thức tiên quyết.',
);
GoRoute skillsRoute() => sectionRoute(skillsSection);

import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const questionsSection = AdminSection(
  '/questions',
  'Ngân hàng câu hỏi',
  'Content Expert',
  'Soạn câu hỏi, nguồn tham khảo, phiên bản và tham số đo.',
);
GoRoute questionsRoute() => sectionRoute(questionsSection);

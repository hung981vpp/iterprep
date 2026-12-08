import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/section_route.dart';

const reviewsSection = AdminSection(
  '/reviews',
  'Kiểm duyệt',
  'Content Expert',
  'Duyệt nội dung và kiểm tra điều kiện đánh giá là hai bước riêng.',
);
GoRoute reviewsRoute() => sectionRoute(reviewsSection);

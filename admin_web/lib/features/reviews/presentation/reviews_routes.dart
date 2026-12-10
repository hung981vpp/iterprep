import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../questions/presentation/questions_screen.dart';

const reviewsSection = AdminSection(
  '/reviews',
  'Kiểm duyệt',
  'Content Expert',
  'Duyệt nội dung và kiểm tra điều kiện đánh giá là hai bước riêng.',
);
GoRoute reviewsRoute() => GoRoute(
  path: '/reviews',
  builder: (c, s) => const QuestionsScreen(reviewQueue: true),
);

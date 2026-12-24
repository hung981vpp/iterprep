import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/admin_detail_page.dart';
import '../../questions/presentation/questions_screen.dart';
import '../../questions/presentation/question_detail_screen.dart';

const reviewsSection = AdminSection(
  '/reviews',
  'Kiểm duyệt',
  'Content Expert',
  'Duyệt nội dung và kiểm tra điều kiện đánh giá là hai bước riêng.',
);
GoRoute reviewsRoute() => GoRoute(
  path: '/reviews',
  builder: (c, s) => const QuestionsScreen(reviewQueue: true),
  routes: [
    GoRoute(
      path: ':id',
      pageBuilder: (c, s) =>
          adminDetailPage(s, QuestionDetailScreen(id: s.pathParameters['id']!)),
    ),
  ],
);

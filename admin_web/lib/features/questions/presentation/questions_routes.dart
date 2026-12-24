import '../../console/presentation/practice_release.dart';

import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/admin_detail_page.dart';
import 'questions_screen.dart';
import 'question_detail_screen.dart';
import 'question_editor_screen.dart';

const questionsSection = AdminSection(
  '/questions',
  'Ngân hàng câu hỏi',
  'Content Expert',
  'Soạn câu hỏi, nguồn tham khảo, phiên bản và tham số đo.',
);
GoRoute questionsRoute() => GoRoute(
  path: '/questions',
  builder: (c, s) => const QuestionsScreen(),
  routes: [
    GoRoute(path: 'new', builder: (c, s) => const QuestionEditorScreen()),
    GoRoute(
      path: ':id',
      pageBuilder: (c, s) =>
          adminDetailPage(s, QuestionDetailScreen(id: s.pathParameters['id']!)),
      routes: [
        GoRoute(
          path: 'practice-release',
          builder: (c, s) => PracticeRelease(id: s.pathParameters['id']!),
        ),
        GoRoute(
          path: 'edit',
          builder: (c, s) => QuestionEditorScreen(id: s.pathParameters['id']!),
        ),
      ],
    ),
  ],
);

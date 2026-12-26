import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/home/presentation/home_routes.dart';
import '../features/assessment/presentation/assessment_routes.dart';
import '../features/assessment/presentation/reassessment_routes.dart';
import '../features/career/presentation/career_routes.dart';
import '../features/learning/presentation/learning_routes.dart';
import '../features/assistant/presentation/assistant_routes.dart';
import '../features/profile/presentation/profile_routes.dart';
import '../features/competency/presentation/competency_routes.dart';
import '../features/practice/presentation/practice_routes.dart';
import '../features/history/presentation/history_routes.dart';
import '../features/auth/presentation/auth_routes.dart';
import '../features/auth/auth_providers.dart';
import '../features/notifications/presentation/notifications_routes.dart';
import '../shared/widgets/feature_placeholder.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: ref.read(authRepositoryProvider).current.account == null
        ? '/login'
        : '/start',
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/home'),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: homeRoutes()),
          StatefulShellBranch(routes: assessmentRoutes()),
          StatefulShellBranch(routes: learningRoutes()),
          StatefulShellBranch(routes: assistantRoutes()),
          StatefulShellBranch(routes: profileRoutes()),
        ],
      ),
      ...careerRoutes(),
      ...competencyRoutes(),
      ...practiceRoutes(),
      ...reassessmentRoutes(),
      ...historyRoutes(),
      ...authRoutes(),
      ...notificationsRoutes(),
    ],
    errorBuilder: (context, state) => const FeaturePlaceholder(
      title: 'Không tìm thấy trang.',
      eyebrow: 'Điều hướng',
      back: true,
      message: 'Đường dẫn này chưa tồn tại trong khung ứng dụng.',
      icon: CupertinoIcons.compass,
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

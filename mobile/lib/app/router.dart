import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/assessment/assessment_screen.dart';
import '../features/career/goal_screen.dart';
import '../features/home/home_screen.dart';
import '../features/learning/learning_screen.dart';
import '../features/profile/profile_screen.dart';
import '../shared/feature_placeholder.dart';
import 'shell.dart';

Page<void> appPage(BuildContext context, GoRouterState state, Widget child) =>
    MediaQuery.disableAnimationsOf(context)
    ? NoTransitionPage(key: state.pageKey, child: child)
    : CupertinoPage(key: state.pageKey, child: child);

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/home'),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                pageBuilder: (context, state) =>
                    appPage(context, state, const HomeScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/assessment',
                pageBuilder: (context, state) =>
                    appPage(context, state, const AssessmentScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/learning',
                pageBuilder: (context, state) =>
                    appPage(context, state, const LearningScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ai',
                pageBuilder: (context, state) => appPage(
                  context,
                  state,
                  const FeaturePlaceholder(
                    title: 'Một người bạn\ncùng học.',
                    eyebrow: 'Trợ lý AI',
                    message: 'Trợ lý sẽ giúp giải thích kiến thức và đề xuất lộ trình có nguồn tham khảo. Dịch vụ AI chưa được kết nối.',
                    icon: CupertinoIcons.sparkles,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                pageBuilder: (context, state) =>
                    appPage(context, state, const ProfileScreen()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/goal',
        pageBuilder: (context, state) =>
            appPage(context, state, const GoalScreen()),
      ),
      GoRoute(
        path: '/competency',
        pageBuilder: (context, state) => appPage(
          context,
          state,
          const FeaturePlaceholder(
            title: 'Hiểu rõ\nnăng lực của bạn.',
            eyebrow: 'Hồ sơ năng lực',
            back: true,
            message: 'Chưa có phiên đánh giá hoàn tất. Khi có đủ bằng chứng, hồ sơ sẽ hiển thị ước lượng năng lực, độ bất định và trạng thái từng kỹ năng.',
            icon: CupertinoIcons.chart_bar_alt_fill,
          ),
        ),
      ),
      GoRoute(
        path: '/history',
        pageBuilder: (context, state) => appPage(
          context,
          state,
          const FeaturePlaceholder(
            title: 'Mỗi bước đi\nđều có ý nghĩa.',
            eyebrow: 'Lịch sử học tập',
            back: true,
            message: 'Chưa có hoạt động. Lịch sử đánh giá và luyện tập sẽ được hiển thị riêng khi các dịch vụ được kết nối.',
            icon: CupertinoIcons.clock,
          ),
        ),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) => appPage(
          context,
          state,
          const FeaturePlaceholder(
            title: 'Chào mừng\nbạn trở lại.',
            eyebrow: 'Tài khoản',
            back: true,
            message: 'Đăng nhập và đăng ký sẽ được kết nối với Supabase Auth ở bước tiếp theo. Hiện bạn đang xem khung ứng dụng, chưa có phiên đăng nhập.',
            icon: CupertinoIcons.person_crop_circle,
          ),
        ),
      ),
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

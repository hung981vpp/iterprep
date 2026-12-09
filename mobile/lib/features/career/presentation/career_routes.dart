import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'goal_screen.dart';
import 'goal_history_screen.dart';

List<RouteBase> careerRoutes() => [
  GoRoute(
    path: '/goal',
    pageBuilder: (context, state) =>
        appPage(context, state, const GoalScreen()),
  ),
  GoRoute(
    path: '/goal/history',
    pageBuilder: (context, state) =>
        appPage(context, state, const GoalHistoryScreen()),
  ),
];

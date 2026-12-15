import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'practice_screen.dart';

List<RouteBase> practiceRoutes() => [
  GoRoute(
    path: '/practice/:plan/:task',
    pageBuilder: (context, state) => appPage(
      context,
      state,
      PracticeScreen(
        planId: state.pathParameters['plan']!,
        taskId: state.pathParameters['task']!,
        sourceGoal: state.uri.queryParameters['goal'],
      ),
    ),
  ),
];

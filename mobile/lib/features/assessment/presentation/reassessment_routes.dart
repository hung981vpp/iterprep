import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'reassessment_screen.dart';

List<RouteBase> reassessmentRoutes() => [
  GoRoute(
    path: '/reassessment/:plan/:task',
    pageBuilder: (context, state) => appPage(
      context,
      state,
      ReassessmentScreen(
        planId: state.pathParameters['plan']!,
        taskId: state.pathParameters['task']!,
        sourceGoal: state.uri.queryParameters['goal'],
        baselineId: state.uri.queryParameters['baseline'],
      ),
    ),
  ),
];

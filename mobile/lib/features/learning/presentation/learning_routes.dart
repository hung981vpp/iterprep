import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'learning_screen.dart';

List<RouteBase> learningRoutes() => [
  GoRoute(
    path: '/learning',
    pageBuilder: (context, state) => appPage(
      context,
      state,
      LearningScreen(
        sourceGoal: state.uri.queryParameters['goal'],
        sourceAssessment: state.uri.queryParameters['assessment'],
      ),
    ),
  ),
];

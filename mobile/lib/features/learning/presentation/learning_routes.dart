import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'learning_screen.dart';

List<RouteBase> learningRoutes() => [
  GoRoute(
    path: '/learning',
    pageBuilder: (context, state) =>
        appPage(context, state, const LearningScreen()),
  ),
];

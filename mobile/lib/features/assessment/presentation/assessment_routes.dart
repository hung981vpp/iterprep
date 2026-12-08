import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'assessment_screen.dart';

List<RouteBase> assessmentRoutes() => [
  GoRoute(
    path: '/assessment',
    pageBuilder: (context, state) =>
        appPage(context, state, const AssessmentScreen()),
  ),
];

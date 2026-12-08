import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'competency_screen.dart';

List<RouteBase> competencyRoutes() => [
  GoRoute(
    path: '/competency',
    pageBuilder: (context, state) =>
        appPage(context, state, const CompetencyScreen()),
  ),
];

import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'history_screen.dart';

List<RouteBase> historyRoutes() => [
  GoRoute(
    path: '/history',
    pageBuilder: (context, state) =>
        appPage(context, state, const HistoryScreen()),
  ),
];

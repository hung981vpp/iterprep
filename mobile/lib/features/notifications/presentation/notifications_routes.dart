import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'notifications_screen.dart';

List<RouteBase> notificationsRoutes() => [
  GoRoute(
    path: '/notifications',
    pageBuilder: (context, state) =>
        appPage(context, state, const NotificationsScreen()),
  ),
];

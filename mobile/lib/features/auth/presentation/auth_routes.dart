import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'auth_screen.dart';

List<RouteBase> authRoutes() => [
  GoRoute(
    path: '/login',
    pageBuilder: (context, state) =>
        appPage(context, state, const LoginScreen()),
  ),
  GoRoute(
    path: '/auth/callback',
    pageBuilder: (context, state) =>
        appPage(context, state, const LoginScreen()),
  ),
];

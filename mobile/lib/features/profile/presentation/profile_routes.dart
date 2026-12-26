import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'profile_screen.dart';
import 'account_screen.dart';
import 'profile_help_screen.dart';

List<RouteBase> profileRoutes() => [
  GoRoute(
    path: '/profile',
    pageBuilder: (context, state) =>
        appPage(context, state, const ProfileScreen()),
  ),
  GoRoute(
    path: '/profile/account',
    pageBuilder: (context, state) =>
        appPage(context, state, const AccountScreen()),
  ),
  GoRoute(
    path: '/profile/help',
    pageBuilder: (context, state) =>
        appPage(context, state, const ProfileHelpScreen()),
  ),
];

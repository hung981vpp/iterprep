import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'home_screen.dart';

List<RouteBase> homeRoutes() => [
  GoRoute(
    path: '/home',
    pageBuilder: (context, state) =>
        appPage(context, state, const HomeScreen()),
  ),
];

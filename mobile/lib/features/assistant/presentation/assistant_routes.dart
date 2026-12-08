import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'assistant_screen.dart';

List<RouteBase> assistantRoutes() => [
  GoRoute(
    path: '/ai',
    pageBuilder: (context, state) =>
        appPage(context, state, const AssistantScreen()),
  ),
];

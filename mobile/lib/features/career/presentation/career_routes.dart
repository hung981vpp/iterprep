import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_page.dart';
import 'goal_screen.dart';
import 'goal_history_screen.dart';
import 'onboarding_screen.dart';
import 'career_entry.dart';

List<RouteBase> careerRoutes() => [
  GoRoute(
    path: '/start',
    pageBuilder: (context, state) =>
        appPage(context, state, const CareerEntryScreen()),
  ),
  GoRoute(
    path: '/onboarding',
    pageBuilder: (context, state) =>
        appPage(context, state, const CareerOnboardingScreen()),
  ),
  GoRoute(
    path: '/goal',
    pageBuilder: (context, state) =>
        appPage(context, state, const GoalScreen()),
  ),
  GoRoute(
    path: '/goal/history',
    pageBuilder: (context, state) =>
        appPage(context, state, const GoalHistoryScreen()),
  ),
];

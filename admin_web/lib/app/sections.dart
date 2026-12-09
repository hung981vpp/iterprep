import 'package:go_router/go_router.dart';

import '../features/overview/presentation/overview_routes.dart';
import '../features/frameworks/presentation/frameworks_routes.dart';
import '../features/skills/presentation/skills_routes.dart';
import '../features/technologies/presentation/technologies_routes.dart';
import '../features/questions/presentation/questions_routes.dart';
import '../features/reviews/presentation/reviews_routes.dart';
import '../features/sources/presentation/sources_routes.dart';
import '../features/reports/presentation/reports_routes.dart';
import '../features/accounts/presentation/accounts_routes.dart';
import '../features/settings/presentation/settings_routes.dart';
import '../features/audit/presentation/audit_routes.dart';

const adminSections = [
  overviewSection,
  frameworksSection,
  skillsSection,
  technologiesSection,
  questionsSection,
  reviewsSection,
  sourcesSection,
  reportsSection,
  accountsSection,
  settingsSection,
  auditSection,
];

List<RouteBase> adminRoutes() => [
  overviewRoute(),
  frameworksRoute(),
  skillsRoute(),
  technologiesRoute(),
  questionsRoute(),
  reviewsRoute(),
  sourcesRoute(),
  reportsRoute(),
  accountsRoute(),
  settingsRoute(),
  auditRoute(),
];

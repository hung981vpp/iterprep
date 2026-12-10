// Public feature API. UI consumers do not need to know about persistence/DTOs.
export 'career_providers.dart'
    show careerCatalogProvider, careerRepositoryProvider, goalRefreshProvider;
export 'domain/career_catalog.dart';
export 'domain/career_goal.dart';
export 'domain/career_repository.dart';
export 'domain/career_role.dart';
export 'presentation/goal_controller.dart' show goalProvider;
export 'presentation/career_entry.dart' show careerEntryRouteProvider;

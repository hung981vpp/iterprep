import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'data/remote_career_repository.dart';
import 'domain/career_catalog.dart';
import 'domain/career_goal.dart';
import 'domain/career_role.dart';
import 'domain/career_repository.dart';

final careerRepositoryProvider = Provider<CareerRepository>(
  (ref) => RemoteCareerRepository(ref.watch(apiClientProvider)),
);
final careerRolesProvider = FutureProvider.autoDispose<List<CareerRole>>(
  (ref) => ref.watch(careerRepositoryProvider).fetchRoles(),
  retry: (retryCount, error) => null,
);
final publishedCatalogProvider = FutureProvider.autoDispose<CareerCatalog>(
  (ref) => ref.watch(careerRepositoryProvider).fetchCatalog(),
  retry: (retryCount, error) => null,
);
final careerCatalogProvider = Provider<CareerCatalog>(
  (ref) =>
      ref.watch(publishedCatalogProvider).asData?.value ??
      const CareerCatalog(technologies: {}, skills: {}, levels: []),
);
final goalRefreshProvider = FutureProvider<CareerGoal?>(
  (ref) => ref.watch(careerRepositoryProvider).refreshGoal(),
  retry: (retryCount, error) => null,
);
final goalHistoryProvider = FutureProvider<List<CareerGoal>>(
  (ref) => ref.watch(careerRepositoryProvider).history(),
  retry: (retryCount, error) => null,
);

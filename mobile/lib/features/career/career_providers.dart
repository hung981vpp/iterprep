import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences_provider.dart';
import 'data/career_repository_impl.dart';
import 'data/sources/career_local_source.dart';
import 'data/sources/preview_career_catalog.dart';
import 'domain/career_catalog.dart';
import 'domain/career_repository.dart';

/// Composition point: replace the preview catalog and local adapter here later.
final careerCatalogProvider = Provider<CareerCatalog>(
  (ref) => CareerCatalog(
    technologies: careerTechnologies,
    skills: {
      for (final role in careerTechnologies.keys)
        role: previewSkillsForRole(role),
    },
  ),
);

final careerRepositoryProvider = Provider<CareerRepository>(
  (ref) => CareerRepositoryImpl(
    source: CareerLocalSource(ref.watch(preferencesProvider)),
    catalog: ref.watch(careerCatalogProvider),
  ),
);

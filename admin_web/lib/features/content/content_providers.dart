import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/admin_api.dart';
import 'data/api_content_repository.dart';
import 'domain/content_models.dart';

final contentRepositoryProvider = Provider<ContentRepository>(
  (ref) => ApiContentRepository(ref.watch(adminApiProvider)),
);
final rolesProvider = FutureProvider<List<CareerRole>>(
  (ref) => ref.watch(contentRepositoryProvider).roles(),
  retry: (n, e) => null,
);
final catalogProvider = FutureProvider.family<List<CatalogItem>, CatalogKind>(
  (ref, kind) => ref.watch(contentRepositoryProvider).catalog(kind),
  retry: (n, e) => null,
);
final frameworksProvider = FutureProvider<List<ContentFramework>>(
  (ref) => ref.watch(contentRepositoryProvider).frameworks(),
  retry: (n, e) => null,
);
final frameworkProvider = FutureProvider.autoDispose
    .family<ContentFramework, String>(
      (ref, id) => ref.watch(contentRepositoryProvider).framework(id),
      retry: (n, e) => null,
    );
final publicationProvider = FutureProvider.autoDispose
    .family<PublicationReport, String>(
      (ref, id) => ref.watch(contentRepositoryProvider).check(id),
      retry: (n, e) => null,
    );

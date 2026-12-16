import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/preferences_provider.dart';
import 'data/session_ownership.dart';
import 'data/api_assessment_repository.dart';
import 'domain/assessment_repository.dart';

final assessmentRepositoryProvider = Provider<AssessmentRepository>(
  (ref) => ApiAssessmentRepository(
    ref.watch(apiClientProvider),
    owners: SessionOwnership(
      ref.watch(preferencesProvider),
      ref.watch(apiUserIdProvider) ?? 'signed-out',
    ),
  ),
);

final assessmentSkillNamesProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>(
      (ref, id) => ref.watch(assessmentRepositoryProvider).skillNames(id),
      retry: (count, error) => null,
    );

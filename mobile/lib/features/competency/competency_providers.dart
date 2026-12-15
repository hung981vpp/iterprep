import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../career/career.dart';
import 'data/api_competency_repository.dart';
import 'domain/competency_profile.dart';
import 'domain/competency_repository.dart';

final competencyRepositoryProvider = Provider<CompetencyRepository>(
  (ref) => ApiCompetencyRepository(ref.watch(apiClientProvider)),
);
final competencyProfileProvider =
    FutureProvider.autoDispose<CompetencyProfile?>((ref) {
      final goal = ref.watch(goalProvider);
      return goal == null
          ? null
          : ref.watch(competencyRepositoryProvider).load(goal);
    }, retry: (count, error) => null);

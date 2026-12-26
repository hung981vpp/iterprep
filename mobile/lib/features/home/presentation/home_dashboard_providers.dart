import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../assessment/assessment.dart';
import '../../assessment/domain/assessment_session.dart';
import '../../assessment/domain/reassessment.dart';
import '../../assessment/reassessment_providers.dart';
import '../../career/career.dart';

final homeCurrentAssessmentProvider =
    FutureProvider.autoDispose<AssessmentSession?>((ref) {
      final user = ref.watch(apiUserIdProvider);
      final goal = ref.watch(goalProvider);
      final sync = ref.watch(goalRefreshProvider);
      if (user == null || goal?.id == null || sync.isLoading || sync.hasError) {
        return null;
      }
      return ref.watch(assessmentRepositoryProvider).current();
    }, retry: (count, error) => null);

final homeRecentAssessmentsProvider =
    FutureProvider.autoDispose<List<AssessmentHistoryEntry>>((ref) {
      final user = ref.watch(apiUserIdProvider);
      final goal = ref.watch(goalProvider);
      final sync = ref.watch(goalRefreshProvider);
      if (user == null || goal?.id == null || sync.isLoading || sync.hasError) {
        return const [];
      }
      return ref.watch(reassessmentRepositoryProvider).history(goal!.id!);
    }, retry: (count, error) => null);

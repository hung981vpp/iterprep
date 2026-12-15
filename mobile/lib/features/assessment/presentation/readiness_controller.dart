import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../career/career.dart';
import '../assessment_providers.dart';
import '../domain/assessment_readiness.dart';

final readinessProvider = FutureProvider.autoDispose<AssessmentReadiness?>((
  ref,
) {
  final goal = ref.watch(goalProvider);
  return goal == null
      ? null
      : ref.watch(assessmentRepositoryProvider).readiness(goal);
}, retry: (count, error) => null);

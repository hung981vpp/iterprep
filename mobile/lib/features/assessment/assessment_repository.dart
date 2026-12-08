import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../career/career.dart';

class AssessmentReadiness {
  const AssessmentReadiness({required this.ready, required this.reason});
  final bool ready;
  final String reason;
}

abstract interface class AssessmentRepository {
  Future<AssessmentReadiness> readiness(CareerGoal goal);
}

/// Preview adapter only. Never claims that a real bank has been checked.
class PreviewAssessmentRepository implements AssessmentRepository {
  @override
  Future<AssessmentReadiness> readiness(CareerGoal goal) async =>
      const AssessmentReadiness(
        ready: false,
        reason:
            'Bản trải nghiệm chưa kết nối ngân hàng câu hỏi đã kiểm duyệt. '
            'Bạn có thể khám phá câu luyện tập mẫu trong lúc chờ mở đánh giá.',
      );
}

final assessmentRepositoryProvider = Provider<AssessmentRepository>(
  (ref) => PreviewAssessmentRepository(),
);
final readinessProvider = FutureProvider.autoDispose<AssessmentReadiness?>((
  ref,
) {
  final goal = ref.watch(goalProvider);
  return goal == null
      ? null
      : ref.watch(assessmentRepositoryProvider).readiness(goal);
});

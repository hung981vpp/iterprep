import '../../career/domain/career_goal.dart';
import '../domain/assessment_readiness.dart';
import '../domain/assessment_repository.dart';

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

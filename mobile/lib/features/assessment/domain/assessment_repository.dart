import '../../career/domain/career_goal.dart';
import 'assessment_readiness.dart';
import 'assessment_session.dart';
import 'reassessment.dart';

abstract interface class AssessmentRepository {
  Future<AssessmentHistoryEntry> identity(AssessmentSession session);
  Future<AssessmentReadiness> readiness(CareerGoal goal);
  Future<Map<String, String>> skillNames(String frameworkId);
  Future<AssessmentSession?> current();
  Future<AssessmentSession> get(String id);
  Future<AssessmentSession> start(String goalId, String key);
  Future<AssessmentSession> answer(
    String id,
    String itemId,
    String optionId,
    String key,
  );
  Future<AssessmentSession> transition(String id, String action, String key);
}

import '../../career/domain/career_goal.dart';
import 'assessment_readiness.dart';

abstract interface class AssessmentRepository {
  Future<AssessmentReadiness> readiness(CareerGoal goal);
}

import '../../career/domain/career_goal.dart';
import 'learning_plan.dart';

abstract interface class LearningRepository {
  Future<LearningCheckpoint> checkpoint(String goalId);
  Future<bool> remember(
    String goalId,
    LearningCheckpoint expected,
    LearningCheckpoint value,
  );
  Future<void> dispatch(String goalId, LearningMutation request);
  Future<LearningBundle> load(CareerGoal goal, LearningCheckpoint checkpoint);
  Future<LearningReadiness> readiness(String goalId, {String? recoveryPlanId});
  Future<LearningPlan> plan(String id);
  Future<List<LearningHistory>> history(String goalId, {String? cursor});
  Future<LearningReceipt> execute(LearningMutation request);
}

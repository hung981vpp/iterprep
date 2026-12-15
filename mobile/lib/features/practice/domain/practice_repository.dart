import '../../career/domain/career_goal.dart';
import 'practice.dart';

abstract interface class PracticeRepository {
  Future<PracticeCheckpoint> checkpoint(PracticeScope scope);
  Future<bool> remember(
    PracticeScope scope,
    PracticeCheckpoint expected,
    PracticeCheckpoint value,
  );
  Future<PracticeBundle> load(
    CareerGoal goal,
    PracticeScope scope,
    PracticeCheckpoint checkpoint,
  );
  Future<List<PracticeHistory>> history(String goalId, {String? cursor});
  Future<PracticeReceipt?> dispatch(
    PracticeScope scope,
    PracticeMutation request,
  );
}

import 'career_goal.dart';

abstract interface class CareerRepository {
  /// Read the already-initialized local cache without starting network work.
  CareerGoal? loadGoal();
  Future<void> saveGoal(CareerGoal goal);
}

import '../domain/career_goal.dart';

class GoalFormState {
  const GoalFormState({required this.goal, this.saving = false, this.error});
  final CareerGoal? goal;
  final bool saving;
  final String? error;
}

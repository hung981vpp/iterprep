import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../career_providers.dart';
import '../domain/career_goal.dart';

final goalProvider = NotifierProvider<GoalController, CareerGoal?>(
  GoalController.new,
);

class GoalController extends Notifier<CareerGoal?> {
  @override
  CareerGoal? build() => ref.watch(careerRepositoryProvider).loadGoal();

  Future<void> save(CareerGoal goal) async {
    await ref.read(careerRepositoryProvider).saveGoal(goal);
    if (ref.mounted) state = goal;
  }
}

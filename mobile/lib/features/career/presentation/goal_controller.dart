import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../career_providers.dart';
import '../domain/career_goal.dart';

final goalProvider = NotifierProvider<GoalController, CareerGoal?>(
  GoalController.new,
);

class GoalController extends Notifier<CareerGoal?> {
  @override
  CareerGoal? build() {
    final repository = ref.watch(careerRepositoryProvider);
    ref.watch(goalRefreshProvider);
    return repository.loadGoal();
  }

  Future<void> save(CareerGoal goal) async {
    final repository = ref.read(careerRepositoryProvider);
    await repository.saveGoal(goal);
    if (ref.mounted &&
        identical(repository, ref.read(careerRepositoryProvider))) {
      state = repository.loadGoal();
      ref.invalidate(goalRefreshProvider);
      ref.invalidate(goalHistoryProvider);
    }
  }
}

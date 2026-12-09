import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../career_providers.dart';
import 'goal_controller.dart';
import 'goal_form_state.dart';

final goalFormProvider =
    NotifierProvider.autoDispose<GoalFormController, GoalFormState>(
      GoalFormController.new,
    );

class GoalFormController extends Notifier<GoalFormState> {
  @override
  GoalFormState build() {
    final catalog = ref.watch(careerCatalogProvider);
    final current = ref.read(goalProvider);
    return GoalFormState(
      goal: current != null && catalog.accepts(current)
          ? current
          : catalog.choose(level: 'Fresher'),
    );
  }

  void selectRole(String role) => _select(role: role);
  void selectLevel(String level) => _select(level: level);
  void selectTechnology(String technology) => _select(technology: technology);
  void _select({String? role, String? level, String? technology}) {
    if (state.saving) return;
    final goal = state.goal;
    state = GoalFormState(
      goal: ref
          .read(careerCatalogProvider)
          .choose(
            role: role ?? goal?.role,
            level: level ?? goal?.level,
            technology: technology ?? goal?.technology,
          ),
    );
  }

  Future<bool> save() async {
    final goal = state.goal;
    if (state.saving || goal == null) return false;
    state = GoalFormState(goal: goal, saving: true);
    final repository = ref.read(careerRepositoryProvider);
    try {
      await ref.read(goalProvider.notifier).save(goal);
      if (!ref.mounted ||
          !identical(repository, ref.read(careerRepositoryProvider))) {
        return false;
      }
      if (ref.mounted) state = GoalFormState(goal: goal);
      return true;
    } catch (error) {
      if (ref.mounted &&
          identical(repository, ref.read(careerRepositoryProvider))) {
        state = GoalFormState(
          goal: goal,
          error: error is ApiFailure
              ? error.message
              : 'Chưa lưu được mục tiêu. Vui lòng thử lại.',
        );
      }
      return false;
    }
  }
}

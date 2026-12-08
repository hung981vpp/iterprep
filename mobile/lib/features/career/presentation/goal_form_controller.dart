import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../career_providers.dart';
import '../domain/career_goal.dart';
import 'goal_controller.dart';
import 'goal_form_state.dart';

final goalFormProvider =
    NotifierProvider.autoDispose<GoalFormController, GoalFormState>(
      GoalFormController.new,
    );

class GoalFormController extends Notifier<GoalFormState> {
  @override
  GoalFormState build() {
    final catalog = ref.read(careerCatalogProvider);
    final role = catalog.roles.first;
    return GoalFormState(
      goal:
          ref.read(goalProvider) ??
          CareerGoal(
            role: role,
            level: 'Fresher',
            technology: catalog.technologiesFor(role).first,
          ),
    );
  }

  void selectRole(String role) {
    final catalog = ref.read(careerCatalogProvider);
    if (state.saving || !catalog.roles.contains(role)) return;
    state = GoalFormState(
      goal: CareerGoal(
        role: role,
        level: state.goal.level,
        technology: catalog.technologiesFor(role).first,
      ),
    );
  }

  void selectLevel(String level) {
    if (state.saving ||
        !ref.read(careerCatalogProvider).levels.contains(level)) {
      return;
    }
    state = GoalFormState(
      goal: CareerGoal(
        role: state.goal.role,
        level: level,
        technology: state.goal.technology,
      ),
    );
  }

  void selectTechnology(String technology) {
    if (state.saving ||
        !ref
            .read(careerCatalogProvider)
            .technologiesFor(state.goal.role)
            .contains(technology)) {
      return;
    }
    state = GoalFormState(
      goal: CareerGoal(
        role: state.goal.role,
        level: state.goal.level,
        technology: technology,
      ),
    );
  }

  Future<bool> save() async {
    if (state.saving) return false;
    final goal = state.goal;
    state = GoalFormState(goal: goal, saving: true);
    try {
      await ref.read(goalProvider.notifier).save(goal);
      if (ref.mounted) state = GoalFormState(goal: goal);
      return true;
    } catch (_) {
      if (ref.mounted) {
        state = GoalFormState(
          goal: goal,
          error: 'Chưa lưu được mục tiêu. Vui lòng thử lại.',
        );
      }
      return false;
    }
  }
}

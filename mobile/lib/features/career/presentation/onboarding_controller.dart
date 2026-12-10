import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../career_providers.dart';
import '../domain/career_role.dart';
import 'goal_controller.dart';

class OnboardingState {
  const OnboardingState({
    this.step = 0,
    this.role,
    this.level,
    this.technology,
    this.saving = false,
    this.error,
  });

  final int step;
  final CareerRole? role;
  final String? level;
  final String? technology;
  final bool saving;
  final String? error;

  OnboardingState copy({int? step, bool? saving, String? error}) =>
      OnboardingState(
        step: step ?? this.step,
        role: role,
        level: level,
        technology: technology,
        saving: saving ?? this.saving,
        error: error,
      );
}

final onboardingProvider =
    NotifierProvider.autoDispose<OnboardingController, OnboardingState>(
      OnboardingController.new,
    );

class OnboardingController extends Notifier<OnboardingState> {
  @override
  OnboardingState build() {
    // A draft belongs to this account and is never imported from legacy cache.
    ref.watch(apiUserIdProvider);
    return const OnboardingState();
  }

  void selectRole(CareerRole role) {
    if (state.saving || role.id == state.role?.id) return;
    final options = ref.read(careerRolesProvider).asData?.value;
    if (options == null || !options.any((r) => r.id == role.id)) return;
    state = OnboardingState(step: 0, role: role);
  }

  void selectLevel(String level) {
    if (state.saving || level == state.level) return;
    state = OnboardingState(step: 1, role: state.role, level: level);
  }

  void selectTechnology(String technology) {
    if (state.saving) return;
    state = OnboardingState(
      step: 2,
      role: state.role,
      level: state.level,
      technology: technology,
    );
  }

  void next() {
    if (state.saving || state.role == null) return;
    final options = ref.read(careerRolesProvider).asData?.value;
    if (options == null || !options.any((r) => r.id == state.role!.id)) return;
    if (state.step == 0 && state.role != null ||
        state.step == 1 && state.level != null) {
      state = state.copy(step: state.step + 1);
    }
  }

  void back() {
    if (!state.saving && state.step > 0) {
      state = state.copy(step: state.step - 1);
    }
  }

  Future<bool> save() async {
    final draft = state;
    if (draft.saving || draft.step != 2) return false;
    final roles = ref.read(careerRolesProvider).asData?.value;
    if (roles == null || !roles.any((r) => r.id == draft.role?.id)) {
      return false;
    }
    final catalog = ref.read(publishedCatalogProvider).asData?.value;
    final matches =
        catalog?.frameworks
            .where(
              (f) =>
                  f.careerRoleId == draft.role?.id &&
                  f.level == draft.level &&
                  f.technology == draft.technology,
            )
            .toList() ??
        [];
    if (matches.isEmpty) return false;
    matches.sort((a, b) => b.version.compareTo(a.version));
    state = draft.copy(saving: true);
    final repository = ref.read(careerRepositoryProvider);
    try {
      await ref.read(goalProvider.notifier).save(matches.first.goal);
      if (!ref.mounted ||
          !identical(repository, ref.read(careerRepositoryProvider))) {
        return false;
      }
      state = draft.copy();
      return true;
    } catch (error) {
      if (ref.mounted &&
          identical(repository, ref.read(careerRepositoryProvider))) {
        state = draft.copy(
          error: error is ApiFailure
              ? error.message
              : 'Chưa lưu được mục tiêu. Bạn thử lại nhé.',
        );
      }
      return false;
    }
  }
}

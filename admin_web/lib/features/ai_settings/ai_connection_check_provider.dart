import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import 'ai_settings_providers.dart';
import 'domain/ai_models.dart';

final aiConnectionCheckProvider = NotifierProvider.autoDispose
    .family<
      AiConnectionCheckController,
      AsyncValue<AiConnectionCheck?>,
      String
    >(AiConnectionCheckController.new);

class AiConnectionCheckController
    extends Notifier<AsyncValue<AiConnectionCheck?>> {
  AiConnectionCheckController(this.providerId);
  final String providerId;
  int _generation = 0;

  @override
  AsyncValue<AiConnectionCheck?> build() {
    ref.watch(aiSettingsRepositoryProvider);
    ref.watch(aiAdminProvider);
    ref.watch(adminSessionProvider);
    ref.onDispose(() => _generation++);
    return const AsyncData(null);
  }

  Future<void> check() async {
    if (state.isLoading || !ref.read(aiAdminProvider)) return;
    final generation = ++_generation;
    final repository = ref.read(aiSettingsRepositoryProvider);
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() async {
      final value = await repository.checkConnection(providerId);
      if (value.providerId != providerId) throw const FormatException();
      return value;
    });
    if (ref.mounted &&
        generation == _generation &&
        ref.read(aiAdminProvider) &&
        identical(repository, ref.read(aiSettingsRepositoryProvider))) {
      state = result;
    }
  }
}

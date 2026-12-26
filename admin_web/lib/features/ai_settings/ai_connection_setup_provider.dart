import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/admin_api.dart';
import '../auth/auth_providers.dart';
import 'ai_settings_providers.dart';
import 'domain/ai_models.dart';

class AiSetupState {
  const AiSetupState({this.result, this.loading = false, this.error});
  final AiConnectionSetup? result;
  final bool loading;
  final String? error;
  bool get busy => loading || (result?.pending ?? false);
}

final aiConnectionSetupProvider = NotifierProvider.autoDispose
    .family<AiConnectionSetupController, AiSetupState, String>(
      AiConnectionSetupController.new,
    );

/// Owns polling and session fences; widgets never perform HTTP or retain keys.
class AiConnectionSetupController extends Notifier<AiSetupState> {
  AiConnectionSetupController(this.providerId);
  final String providerId;
  Timer? _timer;
  int _generation = 0;
  @override
  AiSetupState build() {
    ref.watch(aiSettingsRepositoryProvider);
    ref.watch(aiAdminProvider);
    ref.watch(adminSessionProvider);
    ref.onDispose(() {
      _timer?.cancel();
      _generation++;
    });
    return const AiSetupState();
  }

  Future<void> start(String key) => _request(key: key);
  Future<void> resume(String id) => _request(id: id);

  Future<void> _request({String? key, String? id}) async {
    if (state.loading ||
        !ref.read(aiAdminProvider) ||
        key != null && state.busy) {
      return;
    }
    _timer?.cancel();
    final generation = ++_generation;
    final repository = ref.read(aiSettingsRepositoryProvider);
    bool current() =>
        ref.mounted &&
        generation == _generation &&
        ref.read(aiAdminProvider) &&
        identical(repository, ref.read(aiSettingsRepositoryProvider));
    state = AiSetupState(result: state.result, loading: true);
    try {
      final result = key != null
          ? await repository.startSetup(providerId, key)
          : await repository.setupStatus(id!);
      if (!current()) return;
      if (result.providerId != providerId) throw const FormatException();
      state = AiSetupState(result: result);
      if (result.pending) {
        _timer = Timer(
          const Duration(seconds: 2),
          () => _request(id: result.id),
        );
      } else {
        ref.invalidate(aiDetailProvider(('providers', providerId)));
        ref.invalidate(aiObservationProvider);
      }
    } catch (error) {
      if (current()) {
        // No automatic retry of a POST, and no new upstream calls on poll failure.
        state = AiSetupState(
          result: state.result,
          error: error is ApiFailure
              ? error.message
              : 'Chưa đọc được trạng thái. Hãy tải lại trạng thái.',
        );
      }
    }
  }
}

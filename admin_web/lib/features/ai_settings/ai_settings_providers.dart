import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/admin_api.dart';
import '../auth/account_provider.dart';
import '../auth/auth_providers.dart';
import 'data/api_ai_settings_repository.dart';
import 'domain/ai_models.dart';

final aiSettingsRepositoryProvider = Provider<AiSettingsRepository>(
  (ref) => ApiAiSettingsRepository(ref.watch(adminApiProvider)),
);
final aiAdminProvider = Provider<bool>((ref) {
  final account = ref.watch(adminAccountProvider).asData?.value;
  return account != null &&
      account.id == ref.watch(adminUserIdProvider) &&
      account.roles.contains('admin');
});
final aiObservationProvider = FutureProvider.autoDispose
    .family<AiObservation, (String, String?)>((ref, q) {
      if (!ref.watch(aiAdminProvider)) {
        throw const ApiFailure(
          'Chỉ quản trị viên được phép quản lý AI.',
          status: 403,
        );
      }
      return ref.watch(aiSettingsRepositoryProvider).observe(q.$1, id: q.$2);
    }, retry: (n, e) => null);
final aiPageProvider = FutureProvider.autoDispose
    .family<AiPage, (String, String?, String?, String?)>((ref, q) {
      if (!ref.watch(aiAdminProvider)) {
        throw const ApiFailure(
          'Chỉ quản trị viên được phép quản lý AI.',
          status: 403,
        );
      }
      return ref
          .watch(aiSettingsRepositoryProvider)
          .page(q.$1, cursor: q.$2, purpose: q.$3, status: q.$4);
    }, retry: (n, e) => null);
final aiDetailProvider = FutureProvider.autoDispose
    .family<AiRecord, (String, String)>((ref, q) {
      if (!ref.watch(aiAdminProvider)) {
        throw const ApiFailure(
          'Chỉ quản trị viên được phép quản lý AI.',
          status: 403,
        );
      }
      return ref.watch(aiSettingsRepositoryProvider).detail(q.$1, q.$2);
    }, retry: (n, e) => null);

class AiCommandState {
  const AiCommandState({this.busy = false, this.error});
  final bool busy;
  final String? error;
}

final aiCommandsProvider =
    NotifierProvider.autoDispose<AiCommands, AiCommandState>(AiCommands.new);

class AiCommands extends Notifier<AiCommandState> {
  @override
  AiCommandState build() {
    ref.watch(aiSettingsRepositoryProvider);
    ref.watch(aiAdminProvider);
    return const AiCommandState();
  }

  Future<T?> run<T>(Future<T> Function(AiSettingsRepository) action) async {
    if (state.busy || !ref.read(aiAdminProvider)) return null;
    final repository = ref.read(aiSettingsRepositoryProvider);
    state = const AiCommandState(busy: true);
    try {
      final result = await action(repository);
      if (!ref.mounted ||
          !ref.read(aiAdminProvider) ||
          !identical(repository, ref.read(aiSettingsRepositoryProvider))) {
        return null;
      }
      state = const AiCommandState();
      ref.invalidate(aiPageProvider);
      ref.invalidate(aiDetailProvider);
      ref.invalidate(aiObservationProvider);
      return result;
    } catch (e) {
      if (ref.mounted &&
          identical(repository, ref.read(aiSettingsRepositoryProvider))) {
        state = AiCommandState(
          error: e is ApiFailure ? e.message : 'Chưa hoàn tất thao tác. Vui lòng kiểm tra trạng thái trước khi thử lại.',
        );
      }
      return null;
    }
  }
}

import 'dart:async';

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

class AiModelCatalogState {
  const AiModelCatalogState({
    this.models = const [],
    this.loading = false,
    this.message,
  });
  final List<String> models;
  final bool loading;
  final String? message;
}

final aiModelCatalogProvider =
    NotifierProvider.autoDispose<AiModelCatalog, AiModelCatalogState>(
      AiModelCatalog.new,
    );

class AiModelCatalog extends Notifier<AiModelCatalogState> {
  Timer? _timer;
  int _generation = 0;

  @override
  AiModelCatalogState build() {
    ref.watch(aiSettingsRepositoryProvider);
    ref.watch(aiAdminProvider);
    ref.watch(adminSessionProvider);
    ref.onDispose(() {
      _timer?.cancel();
      _generation++;
    });
    return const AiModelCatalogState();
  }

  void reset() {
    _timer?.cancel();
    _generation++;
    state = const AiModelCatalogState();
  }

  void schedule(
    String baseUrl,
    String apiKey, {
    required bool enabled,
    bool immediate = false,
  }) {
    reset();
    final uri = Uri.tryParse(baseUrl);
    if (!enabled ||
        !ref.read(aiAdminProvider) ||
        apiKey.isEmpty ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return;
    }
    final generation = _generation;
    _timer = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 800),
      () => _load(baseUrl, apiKey, generation),
    );
  }

  Future<void> _load(String baseUrl, String apiKey, int generation) async {
    if (!ref.mounted ||
        generation != _generation ||
        !ref.read(aiAdminProvider)) {
      return;
    }
    final repository = ref.read(aiSettingsRepositoryProvider);
    state = const AiModelCatalogState(loading: true);
    try {
      final models = await repository.discoverModels(baseUrl, apiKey);
      if (!ref.mounted ||
          generation != _generation ||
          !identical(repository, ref.read(aiSettingsRepositoryProvider))) {
        return;
      }
      state = AiModelCatalogState(
        models: models,
        message: models.isEmpty
            ? 'API chưa có danh sách model. Bạn có thể nhập tên model.'
            : null,
      );
    } catch (e) {
      if (ref.mounted &&
          generation == _generation &&
          identical(repository, ref.read(aiSettingsRepositoryProvider))) {
        state = AiModelCatalogState(
          message: e is ApiFailure
              ? e.message
              : 'Chưa lấy được danh sách. Bạn có thể nhập tên model.',
        );
      }
    }
  }
}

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

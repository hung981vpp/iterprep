import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../profile_providers.dart';

class AccountEditState {
  const AccountEditState({this.saving = false, this.error});
  final bool saving;
  final String? error;
}

final accountEditProvider =
    NotifierProvider.autoDispose<AccountController, AccountEditState>(
      AccountController.new,
    );

class AccountController extends Notifier<AccountEditState> {
  @override
  AccountEditState build() {
    ref.watch(apiUserIdProvider);
    return const AccountEditState();
  }

  Future<bool> save(String raw) async {
    if (state.saving) return false;
    final name = raw.trim();
    if (name.isEmpty ||
        name.runes.length > 120 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) {
      state = const AccountEditState(
        error: 'Tên cần từ 1–120 ký tự và nằm trên một dòng.',
      );
      return false;
    }
    state = const AccountEditState(saving: true);
    final repository = ref.read(accountRepositoryProvider);
    try {
      await repository.updateName(name);
      if (ref.mounted &&
          identical(repository, ref.read(accountRepositoryProvider))) {
        state = const AccountEditState();
        ref.invalidate(accountProfileProvider);
        return true;
      }
      return false;
    } catch (e) {
      if (ref.mounted &&
          identical(repository, ref.read(accountRepositoryProvider))) {
        state = AccountEditState(
          error: e is ApiFailure
              ? e.message
              : 'Chưa lưu được tên. Vui lòng thử lại.',
        );
      }
      return false;
    }
  }
}

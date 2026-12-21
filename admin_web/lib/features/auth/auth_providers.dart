import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/supabase_admin_auth.dart';
import 'domain/admin_auth.dart';

final adminAuthProvider = Provider<AdminAuth>(
  (ref) => const UnavailableAdminAuth(),
);
final adminSessionProvider = StreamProvider<AdminSession>(
  (ref) => ref.watch(adminAuthProvider).watch(),
);
final adminUserIdProvider = Provider<String?>((ref) {
  final session = ref.watch(adminSessionProvider);
  return session.asData?.value.userId ??
      (session.isLoading ? ref.watch(adminAuthProvider).current.userId : null);
});

class AuthActionState {
  const AuthActionState({
    this.busy = false,
    this.waitingForProvider = false,
    this.message,
  });
  final bool busy, waitingForProvider;
  final String? message;
}

final authActionProvider = NotifierProvider<AuthActions, AuthActionState>(
  AuthActions.new,
);

class AuthActions extends Notifier<AuthActionState> {
  @override
  AuthActionState build() => const AuthActionState();
  Future<void> signIn(LoginProvider provider) => _run(
    () => ref.read(adminAuthProvider).signIn(provider),
    waitForProvider: true,
  );
  Future<void> signOut() => _run(() => ref.read(adminAuthProvider).signOut());
  Future<void> _run(
    Future<void> Function() action, {
    bool waitForProvider = false,
  }) async {
    if (state.busy) return;
    state = const AuthActionState(busy: true);
    try {
      await action();
      if (ref.mounted) {
        state = AuthActionState(waitingForProvider: waitForProvider);
      }
    } catch (e) {
      if (ref.mounted) {
        state = AuthActionState(
          message: e is AuthFailure
              ? e.message
              : 'Chưa thực hiện được. Vui lòng thử lại.',
        );
      }
    }
  }
}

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
  const AuthActionState({this.busy = false, this.message});
  final bool busy;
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
    message: 'Hoàn tất đăng nhập trong trang nhà cung cấp. Nếu đã hủy, bạn có thể thử lại.',
  );
  Future<void> signOut() => _run(() => ref.read(adminAuthProvider).signOut());
  Future<void> _run(Future<void> Function() action, {String? message}) async {
    if (state.busy) return;
    state = const AuthActionState(busy: true);
    try {
      await action();
      if (ref.mounted) state = AuthActionState(message: message);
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

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth_providers.dart';
import '../domain/auth_repository.dart';

class AuthActionState {
  const AuthActionState({
    this.busy = false,
    this.waiting = false,
    this.message,
  });
  final bool busy;
  final bool waiting;
  final String? message;
}

final authActionProvider = NotifierProvider<AuthController, AuthActionState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthActionState> {
  @override
  AuthActionState build() {
    ref.listen(authSessionProvider, (_, next) {
      final snapshot = next.asData?.value;
      if (snapshot?.account != null || snapshot?.message != null) {
        state = AuthActionState(message: snapshot?.message);
      }
    });
    return AuthActionState(
      message: ref.read(authSessionProvider).asData?.value.message,
    );
  }

  Future<void> signIn(SignInProvider provider) async {
    if (state.busy || state.waiting) return;
    state = const AuthActionState(busy: true);
    try {
      await ref.read(authRepositoryProvider).signIn(provider);
      if (!ref.mounted) return;
      // A callback can complete while the browser is still opening.
      if (!state.busy) return;
      final snapshot = ref.read(authSessionProvider).asData?.value;
      state = AuthActionState(waiting: snapshot?.account == null);
    } on AuthCancelled {
      if (ref.mounted) state = const AuthActionState();
    } catch (error) {
      if (ref.mounted) state = AuthActionState(message: _message(error));
    }
  }

  void retry() {
    if (!state.busy) state = const AuthActionState();
  }

  Future<bool> signOut() async {
    if (state.busy) return false;
    state = const AuthActionState(busy: true);
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (ref.mounted) state = const AuthActionState();
      return true;
    } catch (error) {
      if (ref.mounted) state = AuthActionState(message: _message(error));
      return false;
    }
  }

  String _message(Object error) => error is AuthFailure
      ? error.message
      : 'Chưa thực hiện được. Vui lòng thử lại.';
}

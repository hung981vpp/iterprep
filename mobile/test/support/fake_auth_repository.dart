import 'dart:async';

import 'package:tracnghiem247/features/auth/domain/auth_account.dart';
import 'package:tracnghiem247/features/auth/domain/auth_repository.dart';

class FakeAuthRepository implements AuthRepository {
  final events = StreamController<AuthSnapshot>.broadcast();
  final providers = <SignInProvider>[];
  Completer<void>? launch;
  AuthFailure? failure;
  bool cancelSignIn = false;
  @override
  String? unavailableReason;
  @override
  AuthSnapshot current = const AuthSnapshot();
  @override
  String? get sessionUserId => current.account?.id;
  String? token = 'test-access-token';
  @override
  Future<String?> accessToken() async => token;
  @override
  Stream<AuthSnapshot> watch() => Stream.multi((controller) {
    final subscription = events.stream.listen(controller.add);
    controller.add(current);
    controller.onCancel = subscription.cancel;
  });
  void emit(AuthSnapshot snapshot) {
    current = snapshot;
    events.add(snapshot);
  }

  void signedIn() => emit(
    const AuthSnapshot(
      account: AuthAccount(
        id: 'learner-1',
        email: 'learner@example.com',
        displayName: 'Người học',
      ),
    ),
  );
  @override
  Future<void> signIn(SignInProvider provider) async {
    providers.add(provider);
    if (cancelSignIn) throw const AuthCancelled();
    if (failure != null) throw failure!;
    await launch?.future;
  }

  @override
  Future<void> signOut() async {
    if (failure != null) throw failure!;
    emit(const AuthSnapshot());
  }

  Future<void> dispose() => events.close();
}

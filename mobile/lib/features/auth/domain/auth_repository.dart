import 'auth_account.dart';

enum SignInProvider { google, github }

class AuthSnapshot {
  const AuthSnapshot({this.account, this.message, this.isNewSignIn = false});
  final AuthAccount? account;
  final String? message;
  final bool isNewSignIn;
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
}

class AuthCancelled implements Exception {
  const AuthCancelled();
}

abstract interface class AuthRepository {
  String? get unavailableReason;
  AuthSnapshot get current;
  String? get sessionUserId;
  Stream<AuthSnapshot> watch();
  Future<String?> accessToken();
  Future<void> signIn(SignInProvider provider);
  Future<void> signOut();
}

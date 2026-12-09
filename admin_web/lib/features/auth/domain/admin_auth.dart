class AdminSession {
  const AdminSession({this.userId, this.email, this.message});
  final String? userId, email, message;
}

enum LoginProvider { google, github }

abstract interface class AdminAuth {
  AdminSession get current;
  String? get unavailableReason;
  Stream<AdminSession> watch();
  Future<String?> accessToken();
  Future<void> signIn(LoginProvider provider);
  Future<void> signOut();
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
}

import '../domain/auth_repository.dart';

class UnavailableAuthRepository implements AuthRepository {
  const UnavailableAuthRepository([
    this.unavailableReason = 'Đăng nhập chưa sẵn sàng. Vui lòng quay lại sau.',
  ]);
  @override
  final String unavailableReason;
  @override
  AuthSnapshot get current => const AuthSnapshot();
  @override
  String? get sessionUserId => null;
  @override
  Stream<AuthSnapshot> watch() => Stream.value(current);
  @override
  Future<String?> accessToken() async => null;
  @override
  Future<void> signIn(SignInProvider provider) async =>
      throw AuthFailure(unavailableReason);
  @override
  Future<void> signOut() async => throw AuthFailure(unavailableReason);
}

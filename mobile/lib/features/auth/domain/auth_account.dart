class AuthAccount {
  const AuthAccount({required this.id, this.email, this.displayName});
  final String id;
  final String? email;
  final String? displayName;
  String get label => displayName ?? email ?? 'Tài khoản của bạn';
}

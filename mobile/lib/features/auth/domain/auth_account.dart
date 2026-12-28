class AuthAccount {
  const AuthAccount({
    required this.id,
    this.email,
    this.displayName,
    this.avatarUrl,
  });
  final String id;
  final String? email;
  final String? displayName;
  final String? avatarUrl;
  String get label => displayName ?? email ?? 'Tài khoản của bạn';
}

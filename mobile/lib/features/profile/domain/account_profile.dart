class AccountProfile {
  const AccountProfile({
    required this.id,
    required this.displayName,
    required this.roles,
    this.email,
  });
  final String id, displayName;
  final String? email;
  final List<String> roles;
}

abstract interface class AccountRepository {
  Future<AccountProfile> get();
  Future<AccountProfile> updateName(String name);
}

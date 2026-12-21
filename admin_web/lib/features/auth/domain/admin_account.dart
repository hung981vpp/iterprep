class AdminAccount {
  const AdminAccount({
    required this.id,
    required this.name,
    required this.roles,
    this.avatarUrl,
  });
  final String id, name;
  final String? avatarUrl;
  final List<String> roles;
  bool get canManage => roles.contains('admin') || roles.contains('expert');
  bool get canPublish => roles.contains('expert');
}

abstract interface class AdminAccountRepository {
  Future<AdminAccount> get();
}

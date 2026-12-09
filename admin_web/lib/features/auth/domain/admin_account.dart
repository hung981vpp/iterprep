class AdminAccount {
  const AdminAccount({
    required this.id,
    required this.name,
    required this.roles,
  });
  final String id, name;
  final List<String> roles;
  bool get canManage => roles.contains('admin') || roles.contains('expert');
  bool get canPublish => roles.contains('expert');
}

abstract interface class AdminAccountRepository {
  Future<AdminAccount> get();
}

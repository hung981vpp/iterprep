import '../../../core/network/admin_api.dart';
import '../domain/admin_account.dart';

class ApiAdminAccountRepository implements AdminAccountRepository {
  ApiAdminAccountRepository(this.api);
  final AdminApi api;
  @override
  Future<AdminAccount> get() async {
    final json = await api.request('me') as Map;
    return AdminAccount(
      id: json['id'] as String,
      name: json['display_name'] as String,
      roles: (json['roles'] as List).cast<String>(),
      avatarUrl: json['avatar_url'] as String?,
    );
  }
}

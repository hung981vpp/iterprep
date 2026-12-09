import '../../../core/network/api_client.dart';
import '../domain/account_profile.dart';

class ApiAccountRepository implements AccountRepository {
  ApiAccountRepository(this.api);
  final ApiClient api;
  AccountProfile _profile(dynamic value) {
    final json = value as Map;
    return AccountProfile(
      id: json['id'] as String,
      displayName: json['display_name'] as String,
      email: json['email'] as String?,
      roles: (json['roles'] as List).cast<String>(),
    );
  }

  @override
  Future<AccountProfile> get() async => _profile(await api.request('me'));
  @override
  Future<AccountProfile> updateName(String name) async => _profile(
    await api.request('me', method: 'PATCH', data: {'display_name': name}),
  );
}

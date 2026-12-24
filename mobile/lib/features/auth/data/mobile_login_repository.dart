import '../../../core/network/api_client.dart';

/// Uses the normal identity-bound API client; user/session/time are server supplied.
class MobileLoginRepository {
  MobileLoginRepository(this.api);
  final ApiClient api;

  Future<void> record() async {
    await api.request('me/mobile-login', method: 'POST', data: const {});
  }
}

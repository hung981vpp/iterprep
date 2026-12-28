import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assistant/data/remote_assistant_repository.dart';
import 'package:iterprep/features/assistant/domain/assistant_repository.dart';

import '../../../support/api_adapter.dart';
import '../../../support/fake_auth_repository.dart';

void main() {
  test('Chat uses backend bearer auth and stable request key, never provider settings', () async {
    final auth = FakeAuthRepository()..signedIn();
    addTearDown(auth.dispose);
    const id = '11111111-1111-4111-8111-111111111111';
    final adapter = ApiAdapter(
      (r) => jsonResponse({
        'request_id': id,
        'status': 'SUCCEEDED',
        'reply': 'SYNTHETIC reply',
        'error_code': null,
      }),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repository = RemoteAssistantRepository(
      ApiClient(dio, auth, 'learner-1'),
    );
    final reply = await repository.send(id, [
      const ChatMessage('one', 'user', 'SYNTHETIC input'),
    ]);
    expect(reply, 'SYNTHETIC reply');
    final request = adapter.requests.single;
    expect(request.uri.path, '/v1/assistant/chat');
    expect(request.headers['Idempotency-Key'], id);
    expect(request.headers['Authorization'], 'Bearer test-access-token');
    expect((request.data as Map).keys, ['messages']);
    expect(request.receiveTimeout, const Duration(seconds: 65));
  });
}

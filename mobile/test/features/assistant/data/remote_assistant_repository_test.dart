import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assistant/data/remote_assistant_repository.dart';
import 'package:iterprep/features/assistant/domain/assistant_repository.dart';

import '../../../support/api_adapter.dart';
import '../../../support/fake_auth_repository.dart';

void main() {
  for (final terminal in [false, true]) {
    test('provider outage has a clear message on replay=$terminal', () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      const id = '11111111-1111-4111-8111-111111111111';
      final event = {
        'request_id': id,
        if (terminal) ...{
          'type': 'done',
          'status': 'FAILED',
          'error_code': 'chat_provider_unavailable',
        } else ...{
          'type': 'error',
          'code': 'chat_provider_unavailable',
        },
      };
      final adapter = ApiAdapter(
        (_) => ResponseBody.fromString(
          'data: ${jsonEncode(event)}\n\n',
          200,
          headers: {
            'content-type': ['text/event-stream'],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      await expectLater(
        RemoteAssistantRepository(ApiClient(dio, auth, 'learner-1'))
            .stream(id, [const ChatMessage('user', 'user', 'Synthetic')])
            .drain<void>(),
        throwsA(
          isA<AssistantFailure>()
              .having(
                (e) => e.message,
                'message',
                'Dịch vụ AI đang gián đoạn. Hãy thử gửi lại sau.',
              )
              .having((e) => e.terminal, 'terminal', terminal),
        ),
      );
      expect(adapter.requests.length, 1);
    });
  }

  test(
    'SSE yields real deltas before completion, including split Vietnamese UTF8',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      const id = '11111111-1111-4111-8111-111111111111';
      final wire = StreamController<Uint8List>();
      final adapter = ApiAdapter(
        (_) => ResponseBody(
          wire.stream,
          200,
          headers: {
            'content-type': ['text/event-stream; charset=utf-8'],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final repository = RemoteAssistantRepository(
        ApiClient(dio, auth, 'learner-1'),
      );
      final events = StreamIterator(
        repository.stream(id, [const ChatMessage('user', 'user', 'Synthetic')]),
      );
      addTearDown(events.cancel);
      Future<void> emit(Map<String, Object?> event) async {
        final data = utf8.encode(
          'data: ${jsonEncode({'request_id': id, ...event})}\n\n',
        );
        for (final byte in data) {
          wire.add(Uint8List.fromList([byte]));
        }
      }

      final first = events.moveNext();
      await emit({'type': 'delta', 'text': 'Chào '});
      expect(await first, isTrue);
      expect(events.current.text, 'Chào ');
      expect(events.current.complete, isFalse);
      final second = events.moveNext();
      await emit({'type': 'delta', 'text': 'bạn'});
      expect(await second, isTrue);
      expect(events.current.text, 'bạn');
      final finalEvent = events.moveNext();
      await emit({'type': 'done', 'status': 'SUCCEEDED', 'reply': 'Chào bạn'});
      expect(await finalEvent, isTrue);
      expect(events.current.complete, isTrue);
      expect(events.current.text, 'Chào bạn');
      expect(await events.moveNext(), isFalse);
      await wire.close();
      expect(adapter.requests.single.uri.path, '/v1/assistant/chat/stream');
      expect(adapter.requests.single.headers['Idempotency-Key'], id);
      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer test-access-token',
      );
    },
  );

  for (final ending in ['truncated', 'mismatch', 'wrong_id', 'error']) {
    test('SSE rejects $ending without claiming a completed answer', () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      const id = '11111111-1111-4111-8111-111111111111';
      final frames = [
        {'request_id': id, 'type': 'delta', 'text': 'Synthetic partial'},
        if (ending != 'truncated')
          {
            'request_id': ending == 'wrong_id' ? 'another' : id,
            'type': ending == 'error' ? 'error' : 'done',
            'code': 'upstream_secret',
            'status': 'SUCCEEDED',
            'reply': 'Mismatched final',
          },
      ];
      final adapter = ApiAdapter(
        (_) => ResponseBody.fromString(
          frames.map((f) => 'data: ${jsonEncode(f)}\n\n').join(),
          200,
          headers: {
            'content-type': ['text/event-stream'],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final updates = <ChatUpdate>[];
      final result = RemoteAssistantRepository(
        ApiClient(dio, auth, 'learner-1'),
      ).stream(id, [const ChatMessage('user', 'user', 'Synthetic')]);
      await expectLater(
        result.map((u) {
          updates.add(u);
          return u;
        }).drain<void>(),
        throwsA(isA<AssistantFailure>()),
      );
      expect(updates.length, 1);
      expect(updates.single.complete, isFalse);
    });
  }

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

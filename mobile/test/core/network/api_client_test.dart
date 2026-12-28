import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';

void main() {
  test('Stop cancels HTTP before headers arrive', () async {
    final auth = FakeAuthRepository()..signedIn();
    addTearDown(auth.dispose);
    final started = Completer<void>(), stopped = Completer<void>();
    final signal = Completer<void>();
    final response = Completer<ResponseBody>();
    final adapter = ApiAdapter((options) {
      started.complete();
      options.cancelToken!.whenCancel.then((_) {
        stopped.complete();
      });
      return response.future;
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final request = ApiClient(dio, auth, 'learner-1')
        .stream(
          'assistant/chat/stream',
          data: {},
          idempotencyKey: 'synthetic',
          cancelled: signal.future,
        )
        .drain<void>();
    final assertion = expectLater(request, throwsA(isA<ApiFailure>()));
    await started.future;
    signal.complete();
    await stopped.future.timeout(const Duration(seconds: 1));
    await assertion;
    response.complete(jsonResponse({}));
  });

  test(
    'Streaming rejects late private chunks after logout and closes response',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      var closed = false;
      final wire = StreamController<Uint8List>(
        onCancel: () {
          closed = true;
        },
      );
      final adapter = ApiAdapter(
        (_) => ResponseBody(
          wire.stream,
          200,
          headers: {
            'content-type': ['text/event-stream'],
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final stream = StreamIterator(
        ApiClient(dio, auth, 'learner-1').stream(
          'assistant/chat/stream',
          data: {},
          idempotencyKey: 'synthetic',
        ),
      );
      addTearDown(stream.cancel);
      final first = stream.moveNext();
      wire.add(Uint8List.fromList([1]));
      expect(await first, isTrue);
      await auth.signOut();
      final assertion = expectLater(
        stream.moveNext(),
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'session_changed'),
        ),
      );
      wire.add(Uint8List.fromList([2]));
      await assertion;
      await stream.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(closed, isTrue);
      await wire.close();
    },
  );

  test(
    'Uses latest Supabase access token for every request and preserves /v1',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final adapter = ApiAdapter((_) => jsonResponse({'ok': true}));
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      final api = ApiClient(dio, auth, 'learner-1');
      await api.request('me');
      auth.token = 'refreshed-access-token';
      await api.request('goals');
      expect(adapter.requests.first.uri.path, '/v1/me');
      expect(
        adapter.requests.first.headers['Authorization'],
        'Bearer test-access-token',
      );
      expect(
        adapter.requests.last.headers['Authorization'],
        'Bearer refreshed-access-token',
      );
    },
  );

  test('Unsigned or missing-token requests never reach the network', () async {
    final auth = FakeAuthRepository();
    addTearDown(auth.dispose);
    final adapter = ApiAdapter((_) => jsonResponse({}));
    final dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      ApiClient(dio, auth, null).request('me'),
      throwsA(isA<ApiFailure>()),
    );
    auth.signedIn();
    auth.token = null;
    await expectLater(
      ApiClient(dio, auth, 'learner-1').request('me'),
      throwsA(isA<ApiFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });

  test('Drops a private response after logout', () async {
    final auth = FakeAuthRepository()..signedIn();
    addTearDown(auth.dispose);
    final pending = Completer<ResponseBody>();
    final started = Completer<void>();
    final adapter = ApiAdapter((_) {
      started.complete();
      return pending.future;
    });
    final api = ApiClient(
      Dio()..httpClientAdapter = adapter,
      auth,
      'learner-1',
    );
    final response = api.request('https://api.example.test/v1/me');
    final assertion = expectLater(
      response,
      throwsA(
        isA<ApiFailure>().having((e) => e.code, 'code', 'session_changed'),
      ),
    );
    await started.future;
    await auth.signOut();
    pending.complete(jsonResponse({'display_name': 'Previous user'}));
    await assertion;
  });

  test(
    'Sanitizes server/network diagnostics into a recoverable error',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final adapter = ApiAdapter(
        (_) => jsonResponse({
          'detail': {'code': 'database_unavailable', 'message': 'secret DSN'},
        }, status: 503),
      );
      final api = ApiClient(
        Dio()..httpClientAdapter = adapter,
        auth,
        'learner-1',
      );
      await expectLater(
        api.request('https://api.example.test/v1/me'),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.code, 'code', 'database_unavailable')
              .having(
                (e) => e.message.contains('secret'),
                'no diagnostics',
                false,
              ),
        ),
      );
    },
  );
}

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/core/network/admin_api.dart';
import 'package:iterprep_admin/features/console/data/console_repository.dart';

import '../support/fixtures.dart';

void main() {
  ({ConsoleRepository repo, Adapter adapter, FakeAuth auth}) setup(
    FutureOr<ResponseBody> Function(RequestOptions) fn,
  ) {
    final auth = FakeAuth()..login();
    final adapter = Adapter(fn);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(auth.close);
    addTearDown(dio.close);
    return (
      repo: ConsoleRepository(AdminApi(dio, auth, 'user-1')),
      adapter: adapter,
      auth: auth,
    );
  }

  test(
    'Pagination and filters use authenticated safe read contracts',
    () async {
      final e = setup(
        (r) => jsonResponse({
          'items': [
            {'id': 'x'},
          ],
          'next_cursor': 'next',
        }),
      );
      final page = await e.repo.page(
        'accounts',
        after: 'a',
        status: 'ACTIVE',
        search: 'display',
      );
      expect(page.next, 'next');
      expect(e.adapter.requests.single.queryParameters, {
        'after': 'a',
        'status': 'ACTIVE',
        'search': 'display',
      });
      expect(
        e.adapter.requests.single.headers['Authorization'],
        'Bearer fixture-access',
      );
    },
  );
  test(
    'Single flight preserves deep copied operation and stable key',
    () async {
      final gate = Completer<ResponseBody>();
      final arrived = Completer<void>();
      final e = setup((r) {
        arrived.complete();
        return gate.future;
      });
      final body = <String, dynamic>{
        'expected_roles': ['learner'],
        'role': 'expert',
      };
      final a = e.repo.command('admin/console/accounts/id/role', body);
      final b = e.repo.command('admin/console/accounts/id/role', body);
      (body['expected_roles'] as List).add('admin');
      await arrived.future;
      expect(e.adapter.requests.length, 1);
      expect((e.adapter.requests.single.data as Map)['expected_roles'], [
        'learner',
      ]);
      gate.complete(jsonResponse({'id': 'id', 'status': 'APPLIED'}));
      expect(await a, await b);
      expect(e.repo.pending, isNull);
    },
  );
  test(
    'Uncertain outcomes retain body/key and block another mutation',
    () async {
      var n = 0;
      final e = setup(
        (r) => ++n == 1
            ? throw DioException(
                requestOptions: r,
                type: DioExceptionType.receiveTimeout,
              )
            : jsonResponse({'id': 'id'}),
      );
      await expectLater(
        e.repo.command('write', {'status': 'LOCKED'}),
        throwsA(isA<ApiFailure>()),
      );
      final key = e.repo.pending!.key;
      expect(() => e.repo.command('another', {}), throwsA(isA<ApiFailure>()));
      await e.repo.retry();
      expect(e.adapter.requests.last.headers['Idempotency-Key'], key);
      expect(e.adapter.requests[0].data, e.adapter.requests[1].data);
      expect(e.repo.pending, isNull);
    },
  );
  test(
    'Cumulative three sends survive screen use; no hidden fourth send',
    () async {
      final e = setup(
        (r) => throw DioException(
          requestOptions: r,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      for (var i = 0; i < 3; i++) {
        await expectLater(
          e.repo.command('write', {'id': 'same'}),
          throwsA(isA<ApiFailure>()),
        );
      }
      await expectLater(e.repo.retry(), throwsA(isA<ApiFailure>()));
      expect(e.adapter.requests.length, 3);
      expect(e.repo.pending!.attempts, 3);
    },
  );
  test(
    'Definitive CAS rejection settles request for explicit refreshed action',
    () async {
      final e = setup(
        (r) => jsonResponse({
          'detail': {'code': 'console_conflict'},
        }, status: 409),
      );
      await expectLater(
        e.repo.command('write', {'id': 'same'}),
        throwsA(isA<ApiFailure>()),
      );
      expect(e.repo.pending, isNull);
    },
  );
  test('Account change cannot dispatch saved command', () async {
    final e = setup((r) => jsonResponse({'id': 'same'}));
    e.auth.login('other');
    await expectLater(e.repo.command('write', {}), throwsA(isA<ApiFailure>()));
    expect(e.adapter.requests, isEmpty);
  });
}

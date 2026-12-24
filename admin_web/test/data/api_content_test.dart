import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/core/network/admin_api.dart';
import 'package:iterprep_admin/features/content/data/api_content_repository.dart';
import 'package:iterprep_admin/features/content/domain/content_models.dart';
import 'package:iterprep_admin/features/auth/data/supabase_admin_auth.dart';

import '../support/fixtures.dart';

void main() {
  test('Draft null target stays unknown and review content survives reading and editing', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final frame = frameJson();
    frame['skills'] = [
      {
        ...Map<String, dynamic>.from((frame['skills'] as List).first as Map),
        'target_theta': null,
      },
    ];
    frame['review_content'] = {
      'summary': 'Fixture editorial notes',
      'criteria': [],
    };
    final adapter = Adapter((r) {
      if (r.method == 'PUT') {
        expect(
          ((r.data as Map)['skills'] as List).first['target_theta'],
          isNull,
        );
        expect((r.data as Map).containsKey('review_content'), isFalse);
      }
      return jsonResponse(frame);
    });
    final repo = ApiContentRepository(
      AdminApi(
        Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
          ..httpClientAdapter = adapter,
        auth,
        'user-1',
      ),
    );
    final loaded = await repo.framework('frame-1');
    expect(loaded.skills.single.theta, isNull);
    expect(loaded.reviewContent['summary'], 'Fixture editorial notes');
    await repo.updateSkills(loaded, loaded.skills);
  });
  test('Callback only accepts PKCE or errors at same-origin callback, never another host or token fragment', () {
    final base = Uri.parse('http://localhost:8081/');
    expect(AdminCallback.redirect(base), 'http://localhost:8081/auth/callback');
    for (final path in [
      '/auth/callback?code=value',
      '/auth/callback?error=denied',
    ]) {
      expect(AdminCallback.accepts(base.resolve(path), base), isTrue);
    }
    for (final url in [
      'http://localhost:8080/auth/callback?code=x',
      'https://evil.test/auth/callback?code=x',
      'http://localhost:8081/?code=x',
      'http://localhost:8081/auth/callback#access_token=x',
      'http://localhost:8081/auth/callback',
      '/auth/callback?code=x',
      'click.hwungg.iterprep://login-callback?code=x',
    ]) {
      expect(AdminCallback.accepts(Uri.parse(url), base), isFalse);
    }
  });
  test('Bearer token is read per request, pagination completes, null description stays null', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final adapter = Adapter((r) {
      if (r.method == 'PATCH') {
        return jsonResponse({
          'id': 's1',
          'code': 'sql',
          'name': 'SQL',
          'description': null,
          'misconceptions': [],
          'is_active': true,
        });
      }
      return jsonResponse({
        'items': [
          {
            'code': r.queryParameters['cursor'] == null ? 'a' : 'b',
            'name': 'Tech',
            'is_active': true,
          },
        ],
        'next_cursor': r.queryParameters['cursor'] == null ? 'a' : null,
      });
    });
    final api = AdminApi(
      Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter,
      auth,
      'user-1',
    );
    final repo = ApiContentRepository(api);
    expect((await repo.catalog(CatalogKind.technology)).length, 2);
    auth.token = 'renewed';
    await repo.saveCatalog(
      CatalogKind.skill,
      id: 's1',
      code: 'sql',
      name: 'SQL',
    );
    expect(adapter.requests.last.headers['Authorization'], 'Bearer renewed');
    expect((adapter.requests.last.data as Map)['description'], isNull);
    expect((adapter.requests.last.data as Map).containsKey('code'), isFalse);
  });
  test('Late private response after logout is discarded', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final pending = Completer<ResponseBody>(), started = Completer<void>();
    final adapter = Adapter((_) {
      started.complete();
      return pending.future;
    });
    final api = AdminApi(Dio()..httpClientAdapter = adapter, auth, 'user-1');
    final request = api.request('https://api.example.test/me');
    final check = expectLater(request, throwsA(isA<ApiFailure>()));
    await started.future;
    await auth.signOut();
    pending.complete(jsonResponse({'name': 'old private'}));
    await check;
  });
  test(
    'Create retry reuses key and loads current detail after receipt replay',
    () async {
      final auth = FakeAuth()..login();
      addTearDown(auth.close);
      var attempts = 0;
      final adapter = Adapter((r) {
        if (r.method == 'POST') {
          if (++attempts == 1) {
            throw DioException(
              requestOptions: r,
              type: DioExceptionType.connectionTimeout,
            );
          }
          return jsonResponse(frameJson());
        }
        return jsonResponse(frameJson(revision: 3));
      });
      final repo = ApiContentRepository(
        AdminApi(
          Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
            ..httpClientAdapter = adapter,
          auth,
          'user-1',
        ),
      );
      await expectLater(
        repo.createFramework('role-1', 'INTERN', 'python', []),
        throwsA(isA<ApiFailure>()),
      );
      expect(
        (await repo.createFramework('role-1', 'INTERN', 'python', [])).revision,
        3,
      );
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(
        writes.first.headers['Idempotency-Key'],
        writes.last.headers['Idempotency-Key'],
      );
    },
  );
  test(
    'Server diagnostics are sanitized and denied request triggers access block',
    () async {
      final auth = FakeAuth()..login();
      addTearDown(auth.close);
      ApiFailure? denied;
      final api = AdminApi(
        Dio()
          ..httpClientAdapter = Adapter(
            (_) => jsonResponse({
              'detail': {'code': 'content_forbidden', 'message': 'secret DSN'},
            }, status: 403),
          ),
        auth,
        'user-1',
        onDenied: (e) => denied = e,
      );
      await expectLater(
        api.request('https://api.example.test/private'),
        throwsA(isA<ApiFailure>()),
      );
      expect(denied?.status, 403);
      expect(denied?.message.contains('secret'), isFalse);
    },
  );
}

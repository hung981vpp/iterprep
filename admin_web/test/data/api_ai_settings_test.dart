import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/core/network/admin_api.dart';
import 'package:iterprep_admin/features/ai_settings/data/api_ai_settings_repository.dart';
import 'package:iterprep_admin/features/ai_settings/domain/ai_models.dart';
import 'package:iterprep_admin/features/ai_settings/domain/ai_forms.dart';

import '../support/ai_fixtures.dart';
import '../support/fixtures.dart';

void main() {
  test('Saved connection check sends no key or activation request', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final adapter = Adapter(
      (r) => jsonResponse({
        'provider_id': pId,
        'status': 'CONNECTED',
        'model': 'fixture-model',
        'model_count': 1,
        'checked_at': '2026-12-28T00:00:00Z',
      }),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
    final result = await repo.checkConnection(pId);
    expect(result.model, 'fixture-model');
    expect(adapter.requests.single.path, endsWith('/$pId/check-connection'));
    expect(adapter.requests.single.method, 'POST');
    expect(adapter.requests.single.data, isEmpty);
  });
  test('Setup rejects claimed success without an active configuration', () {
    expect(
      () => AiConnectionSetup({
        'id': jId,
        'provider_id': pId,
        'status': 'SUCCEEDED',
        'phase': 'DONE',
        'result_code': 'setup_enabled',
        'active_config_id': null,
      }),
      throwsFormatException,
    );
    expect(
      () => AiConnectionSetup({
        'id': jId,
        'provider_id': pId,
        'status': 'SUCCEEDED',
        'phase': 'DONE',
        'result_code': 'setup_enabled',
        'active_config_id': '',
      }),
      throwsFormatException,
    );
  });
  test('Model discovery uses one backend POST and no inference or credential storage', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final calls = <Map<String, dynamic>>[];
    final adapter = Adapter((r) {
      calls.add({
        'path': r.uri.toString(),
        'method': r.method,
        'body': {...r.data as Map},
      });
      return jsonResponse({
        'models': ['cx/gpt-5.6-luna(max)'],
        'ignored': 'SYNTHETIC_METADATA',
      });
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
    expect(
      await repo.discoverModels('https://provider.example/v1', 'SYNTHETIC_KEY'),
      ['cx/gpt-5.6-luna(max)'],
    );
    expect(calls.single, {
      'path': 'https://api.example.test/v1/admin/ai/models/discover',
      'method': 'POST',
      'body': {
        'base_url': 'https://provider.example/v1',
        'bearer': 'SYNTHETIC_KEY',
      },
    });
    expect(adapter.requests.single.data, isEmpty);
  });
  test(
    'Model validation identifies the field without exposing server details',
    () async {
      final auth = FakeAuth()..login();
      addTearDown(auth.close);
      final adapter = Adapter(
        (r) => jsonResponse({
          'detail': {
            'code': 'invalid_provider_model',
            'input': 'SYNTHETIC_SECRET_MUST_NOT_DISPLAY',
          },
        }, status: 422),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      await expectLater(
        AdminApi(dio, auth, 'user-1').request('admin/ai/provider-versions'),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.message, 'message', contains('Tên model'))
              .having(
                (e) => e.message,
                'secret',
                isNot(contains('SYNTHETIC_SECRET')),
              ),
        ),
      );
    },
  );
  for (final invalid in [
    'legacy',
    'blocked',
    'signature',
    'reference',
    'limits',
  ]) {
    test('Provider setup refuses incomplete server defaults: $invalid', () {
      final policy = <String, dynamic>{
        'status': 'AVAILABLE',
        'signature': 'VALID',
        'ref': {
          'id': sId,
          'version': 1,
          'sha256': hash,
          'environment': 'test_ui',
        },
        'limits': {...providerLimits},
      };
      if (invalid == 'legacy') policy.remove('limits');
      if (invalid == 'blocked') policy['status'] = 'BLOCKED';
      if (invalid == 'signature') policy['signature'] = null;
      if (invalid == 'reference') (policy['ref'] as Map)['sha256'] = 'invalid';
      if (invalid == 'limits') (policy['limits'] as Map).remove('read_seconds');
      expect(
        AiObservation({
          'policies': {'security_id': policy},
        }).providerDefaults,
        isNull,
      );
    });
  }
  final contracts = jsonDecode(
    File('test/fixtures/ai_contracts.json').readAsStringSync(),
  ) as List;
  for (final row in contracts) {
    test(
      'Exact backend wire contract ${row['command']}, no browser-provider call',
      () async {
        final auth = FakeAuth()..login();
        addTearDown(auth.close);
        final adapter = Adapter(
          (r) => jsonResponse({
            'id': pId,
            'status': 'DRAFT',
            'credential_display': '********',
            'ciphertext': 'SYNTHETIC_STORED_MUST_DROP',
          }),
        );
        final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
          ..httpClientAdapter = adapter;
        addTearDown(dio.close);
        final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
        final impact = row['action'] == null
            ? null
            : AiImpact({
                'target_id': row['id'],
                'action': row['action'],
                'etag': 'operation-head:2',
                'counts': {
                  'learner_jobs': 1,
                  'plans': 2,
                  'admin_jobs': 0,
                  'total': 3,
                },
                'expires_at': 4102444800,
                'confirmation_token': 'SYNTHETIC_impact_token',
              });
        final body = Map<String, dynamic>.from(row['body'] as Map);
        final result = await repo.command(
          row['command'],
          body,
          key: jId,
          id: row['id'],
          impact: impact,
        );
        final r = adapter.requests.single;
        expect(
          r.uri.toString(),
          'https://api.example.test/v1/admin/ai/${row['path']}',
        );
        expect(r.method, 'POST');
        expect(r.data, body);
        expect(r.headers['Idempotency-Key'], jId);
        expect(r.headers['If-Match'], impact?.etag);
        expect(result.fields.containsKey('ciphertext'), isFalse);
        expect(result.fields.containsKey('credential_display'), isFalse);
      },
    );
  }
  test('Provider/operation pagination and index after cursor follow distinct contracts', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final adapter = Adapter(
      (r) => jsonResponse({'items': [], 'next_cursor': 'SYNTHETIC_CURSOR'}),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
    expect(
      (await repo.page(
        'providers',
        purpose: 'EMBEDDING',
        status: 'DRAFT',
        cursor: 'SAFE_CURSOR',
      )).cursor,
      'SYNTHETIC_CURSOR',
    );
    expect(adapter.requests.last.queryParameters, {
      'limit': 25,
      'cursor': 'SAFE_CURSOR',
      'purpose': 'EMBEDDING',
      'state': 'DRAFT',
    });
    await repo.page('indexes', cursor: iId);
    expect(adapter.requests.last.queryParameters, {'limit': 25, 'after': iId});
  });
  test(
    'Same explicit mutation key remains stable; no hidden retries',
    () async {
      final auth = FakeAuth()..login();
      addTearDown(auth.close);
      var calls = 0;
      final adapter = Adapter((r) {
        if (++calls == 1) {
          throw DioException(
            requestOptions: r,
            type: DioExceptionType.connectionTimeout,
          );
        }
        return jsonResponse({'id': cId, 'status': 'DRAFT'});
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
      final body = Map<String, dynamic>.from(
        (contracts.firstWhere((e) => e['command'] == 'create-config')['body'])
            as Map,
      );
      await expectLater(
        repo.command('create-config', body, key: jId),
        throwsA(isA<ApiFailure>()),
      );
      expect(calls, 1);
      await repo.command('create-config', body, key: jId);
      expect(adapter.requests.map((r) => r.headers['Idempotency-Key']), [
        jId,
        jId,
      ]);
    },
  );
  test('Activation and malformed IDs are blocked before network', () async {
    final auth = FakeAuth()..login();
    addTearDown(auth.close);
    final adapter = Adapter((r) => jsonResponse({}));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
    await expectLater(
      repo.command('activate', {}, key: jId, id: cId),
      throwsA(isA<ApiFailure>()),
    );
    await expectLater(
      repo.detail('providers', 'https://evil.invalid'),
      throwsA(isA<ApiFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });
  test(
    'Late response after account switch is rejected without exposing raw body',
    () async {
      final auth = FakeAuth()..login();
      addTearDown(auth.close);
      final pending = Completer<ResponseBody>();
      final started = Completer<void>();
      final adapter = Adapter((r) {
        started.complete();
        return pending.future;
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final repo = ApiAiSettingsRepository(AdminApi(dio, auth, 'user-1'));
      final future = repo.detail('providers', pId);
      final checked = expectLater(future, throwsA(isA<ApiFailure>()));
      await started.future;
      auth.login('other-user');
      pending.complete(jsonResponse({'provider': providerJson}));
      await checked;
    },
  );
  test('Field validation rejects nonfinite numbers, duplicate sources and incomplete bounds', () {
    for (final v in ['NaN', 'Infinity', '0', '-1', '1.5']) {
      expect(
        () => validateAiFields(
          const [AiField('count', 'Số lượng', type: 'int')],
          {'count': v},
        ),
        throwsFormatException,
      );
    }
    expect(
      () => validateAiFields(
        const [AiField('source_ids', 'Nguồn', type: 'uuids')],
        {'source_ids': '$sId,$sId'},
      ),
      throwsFormatException,
    );
    expect(() => validateAiFields(limitFields, {}), throwsFormatException);
    expect(aiUuid(), matches(RegExp(r'^[0-9a-f-]{36}$')));
  });
}

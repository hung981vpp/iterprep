import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/competency/data/api_competency_repository.dart';
import 'package:iterprep/features/competency/domain/competency_profile.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';

Map<String, dynamic> fixture() => jsonDecode(
  File('test/fixtures/competency_contract.json').readAsStringSync(),
) as Map<String, dynamic>;
const goal = CareerGoal(
  id: '00000000-0000-4000-8000-000000000002',
  frameworkId: '00000000-0000-4000-8000-000000000006',
  version: 1,
  role: 'Backend Developer',
  level: 'Fresher',
  technology: 'Python',
  isCurrent: true,
);

class Harness {
  final raw = fixture();
  final auth = FakeAuthRepository()..signedIn();
  late final ApiAdapter adapter;
  late final ApiCompetencyRepository repo;
  int summaries = 0;
  Object? secondSummary;
  Completer<ResponseBody>? pending;
  Harness() {
    adapter = ApiAdapter((o) {
      if (pending != null) return pending!.future;
      if (o.path.endsWith('skill-summary')) {
        summaries++;
        return jsonResponse(
          summaries > 1 && secondSummary != null
              ? secondSummary
              : raw['summary'],
        );
      }
      if (o.path.startsWith('catalog/')) return jsonResponse(raw['framework']);
      if (o.path.endsWith('/result')) return jsonResponse(raw['result']);
      if (o.path.endsWith('/assessments')) return jsonResponse(raw['history']);
      throw StateError('Unexpected route ${o.path}');
    });
    repo = ApiCompetencyRepository(
      ApiClient(
        Dio(BaseOptions(baseUrl: 'https://fixture.invalid/v1/'))
          ..httpClientAdapter = adapter,
        auth,
        'learner-1',
      ),
    );
    addTearDown(auth.dispose);
  }
}

void main() {
  test(
    'published contract joins exact IDs with bearer-only authenticated GETs',
    () async {
      final h = Harness();
      final p = await h.repo.load(goal);
      expect(p.availability, CompetencyAvailability.published);
      expect(p.skills.map((s) => s.name), ['Python cơ bản', 'SQL quan hệ']);
      expect(p.skills.map((s) => s.status), ['MET', 'BELOW']);
      expect(p.skills.last.target, 0.5);
      expect(p.skills.last.theta, -0.4);
      expect(p.skills.last.sd, 0.6);
      expect(p.skills.last.evidenceCount, 12);
      expect(h.summaries, 2);
      expect(h.adapter.requests.map((r) => r.path), [
        'goals/${goal.id}/skill-summary',
        'catalog/frameworks/${goal.frameworkId}',
        'assessments/${p.assessmentId}/result',
        'goals/${goal.id}/skill-summary',
      ]);
      for (final r in h.adapter.requests) {
        expect(r.method, 'GET');
        expect(r.headers['Authorization'], 'Bearer test-access-token');
        expect(r.data, isNull);
      }
    },
  );
  test(
    'missing uncertainty does not invent SD or discard a published theta',
    () async {
      final h = Harness();
      h.raw['summary']['skills'][0]['posterior_sd'] = null;
      h.raw['result']['results'][0]['posterior_sd'] = null;
      final p = await h.repo.load(goal);
      expect(p.availability, CompetencyAvailability.published);
      expect(p.skills.first.theta, 0.3);
      expect(p.skills.first.sd, isNull);
    },
  );
  for (final empty in [true, false]) {
    test(
      'unavailable summary ignores unpublished numbers; empty=$empty',
      () async {
        final h = Harness();
        h.raw['summary']['available'] = false;
        h.raw['summary']['skills'] = [
          {'theta_hat': 99999},
        ];
        if (empty) h.raw['history'] = [];
        final p = await h.repo.load(goal);
        expect(
          p.availability,
          empty
              ? CompetencyAvailability.empty
              : CompetencyAvailability.insufficient,
        );
        expect(p.skills, isEmpty);
        expect(p.assessmentId, isNull);
        expect(h.adapter.requests.length, 2);
        expect(h.adapter.requests.last.queryParameters, {'limit': 1});
      },
    );
  }
  final mutations = <String, void Function(Map<String, dynamic>)>{
    'framework version': (f) => f['framework']['version'] = 2,
    'framework identity': (f) => f['framework']['id'] = 'wrong',
    'wrong goal': (f) => f['result']['goal_id'] = 'other-goal',
    'wrong assessment': (f) => f['result']['id'] = 'other-assessment',
    'target mismatch': (f) => f['framework']['skills'][0]['target_theta'] = 2.0,
    'scale mismatch': (f) =>
        f['summary']['skills'][0]['scale_key'] = 'another-scale',
    'missing skill': (f) => (f['summary']['skills'] as List).removeLast(),
    'status mismatch': (f) => f['result']['results'][0]['status'] = 'BELOW',
    'count mismatch': (f) => f['result']['results'][0]['evidence_count'] = 11,
    'theta mismatch': (f) => f['result']['results'][0]['theta_hat'] = 0.9,
    'uncertainty mismatch': (f) =>
        f['result']['results'][0]['posterior_sd'] = 0.9,
  };
  for (final entry in mutations.entries) {
    test('${entry.key} fails closed without numbers', () async {
      final h = Harness();
      entry.value(h.raw);
      final p = await h.repo.load(goal);
      expect(p.availability, CompetencyAvailability.stale);
      expect(p.skills, isEmpty);
    });
  }
  for (final mutation in ['unpublished', 'exploratory', 'not completed']) {
    test(
      '$mutation result cannot expose numbers despite available summary',
      () async {
        final h = Harness();
        if (mutation == 'unpublished') {
          h.raw['result']['result_available'] = false;
        }
        if (mutation == 'exploratory') {
          h.raw['result']['measurement_mode'] = 'EXPLORATORY';
        }
        if (mutation == 'not completed') {
          h.raw['result']['status'] = 'CANCELLED';
        }
        final p = await h.repo.load(goal);
        expect(p.availability, CompetencyAvailability.insufficient);
        expect(p.skills, isEmpty);
      },
    );
  }
  for (final changed in ['withdrawn', 'new result', 'changed evidence']) {
    test('summary recheck detects $changed', () async {
      final h = Harness();
      final next = fixture()['summary'];
      if (changed == 'withdrawn') next['available'] = false;
      if (changed == 'new result') next['assessment_id'] = 'new-result';
      if (changed == 'changed evidence') {
        next['skills'][0]['evidence_count'] = 99;
      }
      h.secondSummary = next;
      final p = await h.repo.load(goal);
      expect(p.availability, CompetencyAvailability.stale);
      expect(p.skills, isEmpty);
    });
  }
  for (final invalid in [
    'duplicate',
    'negative SD',
    'negative count',
    'unknown status',
    'NaN',
  ]) {
    test('malformed $invalid is rejected', () async {
      final h = Harness();
      final row = h.raw['summary']['skills'][0];
      final result = h.raw['result']['results'][0];
      switch (invalid) {
        case 'duplicate':
          h.raw['summary']['skills'].add(Map.of(row));
        case 'negative SD':
          row['posterior_sd'] = -1;
          result['posterior_sd'] = -1;
        case 'negative count':
          row['evidence_count'] = -1;
          result['evidence_count'] = -1;
        case 'unknown status':
          row['status'] = 'FAKE';
          result['status'] = 'FAKE';
        case 'NaN':
          row['target_theta'] = 'NaN';
      }
      await expectLater(h.repo.load(goal), throwsA(anything));
    });
  }
  for (final status in [401, 403, 500]) {
    test('HTTP $status remains an error, no cached score fallback', () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final a = ApiAdapter(
        (_) => jsonResponse({
          'detail': {'code': 'not_allowed', 'message': 'PRIVATE TRACE'},
        }, status: status),
      );
      final r = ApiCompetencyRepository(
        ApiClient(
          Dio(BaseOptions(baseUrl: 'https://fixture.invalid/v1/'))
            ..httpClientAdapter = a,
          auth,
          'learner-1',
        ),
      );
      await expectLater(
        r.load(goal),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.statusCode, 'status', status)
              .having(
                (e) => e.message,
                'safe message',
                isNot(contains('PRIVATE')),
              ),
        ),
      );
    });
  }
  test(
    'late response after logout is rejected before profile assembly',
    () async {
      final h = Harness()..pending = Completer<ResponseBody>();
      final request = h.repo.load(goal);
      final assertion = expectLater(request, throwsA(isA<ApiFailure>()));
      await Future<void>.delayed(Duration.zero);
      h.auth.emit(const AuthSnapshot());
      h.pending!.complete(jsonResponse(h.raw['summary']));
      await assertion;
      expect(h.adapter.requests.length, 1);
    },
  );
  test('preview goal never triggers operational HTTP', () async {
    final h = Harness();
    final p = await h.repo.load(
      const CareerGoal(role: 'Preview', level: 'Fresher', technology: 'Python'),
    );
    expect(p.availability, CompetencyAvailability.stale);
    expect(h.adapter.requests, isEmpty);
  });
}

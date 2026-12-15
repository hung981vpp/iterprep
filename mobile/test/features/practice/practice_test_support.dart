import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/practice/data/api_practice_repository.dart';
import 'package:iterprep/features/practice/data/practice_journal.dart';
import 'package:iterprep/features/practice/domain/practice.dart';
import 'package:iterprep/features/practice/practice_providers.dart';
import 'package:iterprep/features/practice/presentation/practice_controller.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';
import '../../support/fake_onboarding_repository.dart';
export '../../support/api_adapter.dart';
export '../learning/learning_test_support.dart' show goal, fixtureId;
import '../learning/learning_test_support.dart' show goal, fixtureId;

Map<String, dynamic> practiceFixture() =>
    jsonDecode(File('test/fixtures/practice_contract.json').readAsStringSync())
        as Map<String, dynamic>;
final scope = PracticeScope(goal.id!, fixtureId(10), fixtureId(21));
final studyScope = PracticeScope(goal.id!, fixtureId(10), fixtureId(20));
final now = DateTime.utc(2026, 12, 15);

class PracticeHarness {
  PracticeHarness(this.preferences) {
    f['history'] = <dynamic>[];
    adapter = ApiAdapter((request) {
      if (request.method == 'POST') {
        return onPost == null ? server(request) : onPost!(request);
      }
      return onGet?.call(request) ?? read(request);
    });
    api = ApiClient(
      Dio(BaseOptions(baseUrl: 'https://fixture.invalid/v1/'))
        ..httpClientAdapter = adapter,
      auth,
      'learner-1',
    );
  }
  final SharedPreferences preferences;
  final auth = FakeAuthRepository()..signedIn();
  final f = practiceFixture();
  late final ApiAdapter adapter;
  late final ApiClient api;
  FutureOr<ResponseBody> Function(RequestOptions)? onPost;
  ResponseBody? Function(RequestOptions)? onGet;
  final items = <String, Map<String, dynamic>>{},
      receipts = <String, ({String body, Object? value, int status})>{};
  int issueCount = 0,
      answerCount = 0,
      hintCount = 0,
      reportCount = 0,
      generationCount = 0,
      completeCount = 0;
  Map<String, dynamic> get plan => f['plan'] as Map<String, dynamic>;
  List<RequestOptions> get posts =>
      adapter.requests.where((r) => r.method == 'POST').toList();
  ApiPracticeRepository repository({String user = 'learner-1'}) =>
      ApiPracticeRepository(api, PracticeJournal(preferences, user));
  ResponseBody read(RequestOptions r) {
    if (r.path.startsWith('catalog/')) return jsonResponse(f['framework']);
    if (r.path.endsWith('learning-readiness')) {
      return jsonResponse({
        'ready': true,
        'code': 'ready',
        'assessment_id': plan['assessment_id'],
      });
    }
    if (r.path.endsWith('active-plan')) return jsonResponse(plan);
    if (r.path.endsWith('/plans')) return jsonResponse([]);
    if (r.path.startsWith('plans/')) return jsonResponse(plan);
    if (r.path.endsWith('practice-readiness')) {
      if (plan['tasks'][0]['status'] != 'COMPLETED') {
        return jsonResponse({
          'ready': false,
          'code': 'task_prerequisite_incomplete',
        });
      }
      return jsonResponse(f['readiness']);
    }
    if (r.path.startsWith('practice-items/')) {
      return jsonResponse(items[r.path.split('/').last] ?? f['issued']);
    }
    if (r.path.startsWith('practice-generations/')) {
      return jsonResponse(f['generation']);
    }
    if (r.path.endsWith('practice-history')) return jsonResponse(f['history']);
    throw StateError('Unexpected fixture GET ${r.path}');
  }

  ResponseBody server(RequestOptions r) {
    final identity = '${r.path}:${r.headers['Idempotency-Key']}',
        body = jsonEncode(r.data);
    final old = receipts[identity];
    if (old != null) {
      if (old.body != body) {
        return jsonResponse({
          'detail': {'code': 'idempotency_conflict'},
        }, status: 409);
      }
      return jsonResponse(old.value, status: old.status);
    }
    Object? value;
    int status = 200;
    if (r.path.endsWith('practice-generations')) {
      generationCount++;
      f['generation']['status'] = 'QUEUED';
      value = f['generation_receipt'];
      status = 202;
    } else if (r.path == 'practice-items') {
      issueCount++;
      final item = Map<String, dynamic>.from(f['issued'] as Map)
        ..['id'] = fixtureId(59 + issueCount);
      items[item['id'] as String] = item;
      (f['history'] as List).insert(0, {
        ...practiceFixture()['history'][0],
        'id': item['id'],
      });
      value = item;
      status = 201;
    } else if (r.path.endsWith('/answer')) {
      final id = r.path.split('/')[1],
          item = items[id] ?? Map<String, dynamic>.from(f['issued'] as Map);
      if (!item['evidence_current'] ||
          !DateTime.parse(item['expires_at'] as String).isAfter(now)) {
        item['status'] = 'VOID';
        items[id] = item;
        value = {
          'detail': {
            'code': item['evidence_current'] == true
                ? 'practice_item_expired'
                : 'practice_evidence_withdrawn',
          },
        };
        status = 409;
      } else {
        answerCount++;
        final feedback = Map<String, dynamic>.from(
          f['answered']['feedback'] as Map,
        );
        feedback['selected_option'] = (r.data as Map)['option_id'];
        feedback['is_correct'] = feedback['selected_option'] == 'stable-six';
        if (!feedback['is_correct']) {
          feedback['progress'] = {
            'answered': 1,
            'qualifying_answers': 1,
            'correct': 0,
            'accuracy': 0.0,
          };
        }
        item['status'] = 'ANSWERED';
        item['feedback'] = feedback;
        items[id] = item;
        value = item;
        for (final row in f['history'] as List) {
          if (row['id'] == id) {
            row['state'] = 'ANSWERED';
            row['is_correct'] = feedback['is_correct'];
          }
        }
        plan['tasks'][1]['progress'] = feedback['progress'];
        plan['tasks'][1]['status'] = 'IN_PROGRESS';
      }
    } else if (r.path.endsWith('/hint')) {
      hintCount++;
      final id = r.path.split('/')[1];
      final item = items[id] ?? Map<String, dynamic>.from(f['issued'] as Map);
      item['hint_count'] = (item['hint_count'] as int) + 1;
      items[id] = item;
      value = {...f['hint'], 'id': id, 'hint_count': item['hint_count']};
    } else if (r.path.endsWith('/reports')) {
      reportCount++;
      value = {...f['report'], 'practice_item_id': r.path.split('/')[1]};
      status = 201;
    } else if (r.path.endsWith('/complete')) {
      final task = (plan['tasks'] as List).firstWhere(
        (t) => t['id'] == r.path.split('/')[1],
      ) as Map;
      if (task['task_type'] == 'PRACTICE' &&
          task['progress']['qualifying_answers'] <
              task['practice_criteria']['min_answers']) {
        value = {
          'detail': {'code': 'practice_criteria_not_met'},
        };
        status = 409;
      } else {
        completeCount++;
        task['status'] = 'COMPLETED';
        value = plan;
      }
    } else {
      throw StateError('Unexpected fixture POST ${r.path}');
    }
    final frozen = jsonDecode(jsonEncode(value));
    receipts[identity] = (body: body, value: frozen, status: status);
    return jsonResponse(frozen, status: status);
  }

  Future<void> seed({String state = 'ISSUED', PracticeScope? selected}) async {
    final item = Map<String, dynamic>.from(
      f[state == 'ANSWERED' ? 'answered' : 'issued'] as Map,
    )..['status'] = state;
    items[fixtureId(60)] = item;
    if (state == 'ANSWERED') {
      plan['tasks'][1]['progress'] = item['feedback']['progress'];
      plan['tasks'][1]['status'] = 'IN_PROGRESS';
    }
    issueCount = 1;
    f['history'] = [
      {
        ...practiceFixture()['history'][0],
        'state': state,
        'is_correct': state == 'ANSWERED' ? true : null,
      },
    ];
    final repo = repository(),
        s = selected ?? scope,
        current = await repository().checkpoint(selected ?? scope);
    expect(
      await repo.remember(
        s,
        current,
        PracticeCheckpoint(itemId: fixtureId(60)),
      ),
      isTrue,
    );
  }
}

Future<PracticeHarness> harness() async {
  SharedPreferences.setMockInitialValues({});
  final h = PracticeHarness(await SharedPreferences.getInstance());
  addTearDown(h.auth.dispose);
  return h;
}

Future<PracticeView> viewWhen(
  ProviderContainer c,
  PracticeScope s,
  bool Function(PracticeView) test,
) async {
  final provider = practiceControllerProvider(s),
      current = c.read(practiceControllerProvider(s));
  if (test(current)) return current;
  final done = Completer<PracticeView>();
  final subscription = c.listen(provider, (_, v) {
    if (!done.isCompleted && test(v)) done.complete(v);
  });
  try {
    return await done.future;
  } finally {
    subscription.close();
  }
}

Future<ProviderContainer> controller(
  PracticeHarness h, {
  PracticeScope? selected,
}) async {
  final s = selected ?? scope,
      career = FakeOnboardingRepository()..current = goal;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      practiceRepositoryProvider.overrideWithValue(h.repository()),
      practiceClockProvider.overrideWithValue(() => now),
    ],
  );
  final keep = c.listen(practiceControllerProvider(s), (_, _) {});
  addTearDown(keep.close);
  addTearDown(c.dispose);
  await viewWhen(c, s, (v) => !v.loading);
  return c;
}

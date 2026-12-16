import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/data/learning_journal.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';
import 'learning_test_support.dart';

Future<
  ({
    ApiLearningRepository repo,
    ApiAdapter adapter,
    FakeAuthRepository auth,
    SharedPreferences prefs,
  })
>
harness({FutureOr<ResponseBody> Function(RequestOptions)? respond}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final auth = FakeAuthRepository()..signedIn();
  addTearDown(auth.dispose);
  final f = learningFixture();
  final adapter = ApiAdapter(
    respond ??
        (o) {
          if (o.path.endsWith('/adjustments')) {
            return jsonResponse({...f['job'] as Map, 'kind': 'ADJUST'});
          }
          if (o.method == 'POST') {
            return jsonResponse(
              o.path.contains('learning-plan-jobs') ||
                      o.path.contains('replacements')
                  ? f['job']
                  : f['draft'],
            );
          }
          if (o.path.contains('catalog/')) return jsonResponse(f['framework']);
          if (o.path.endsWith('learning-readiness')) {
            return jsonResponse(f['readiness']);
          }
          if (o.path.endsWith('recovery-readiness')) {
            return jsonResponse(f['recovery']);
          }
          if (o.path.endsWith('active-plan')) return jsonResponse(f['active']);
          if (o.path.endsWith('/plans')) return jsonResponse(f['history']);
          if (o.path.startsWith('ai/')) return jsonResponse(f['job']);
          if (o.path.startsWith('plans/')) return jsonResponse(f['draft']);
          throw StateError('Unexpected fixture path ${o.path}');
        },
  );
  final repo = ApiLearningRepository(
    ApiClient(
      Dio(BaseOptions(baseUrl: 'https://fixture.invalid/v1/'))
        ..httpClientAdapter = adapter,
      auth,
      'learner-1',
    ),
    LearningJournal(prefs, 'learner-1'),
  );
  return (repo: repo, adapter: adapter, auth: auth, prefs: prefs);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'authenticated reads restore exact job/plan and backend progress',
    () async {
      final h = await harness();
      final result = await h.repo.load(
        goal,
        LearningCheckpoint(
          jobId: fixtureId(11),
          planId: fixtureId(10),
          assessmentId: fixtureId(1),
        ),
      );
      expect(result.job!.id, fixtureId(11));
      expect(result.selected!.status, 'ACTIVE');
      expect(result.selected!.id, result.active!.id);
      expect(
        h.adapter.requests.where((r) => r.path == 'plans/${fixtureId(10)}'),
        isEmpty,
      );
      expect(result.active!.status, 'ACTIVE');
      expect(result.active!.tasks.last.answered, 4);
      expect(result.active!.tasks.last.qualifying, 2);
      expect(result.active!.tasks.last.correct, 3);
      expect(
        result.selected!.tasks.first.sources.first.locator,
        contains('mục 2.1'),
      );
      expect(result.names[fixtureId(4)], 'Python cơ bản');
      for (final r in h.adapter.requests) {
        expect(r.method, 'GET');
        expect(r.headers['Authorization'], 'Bearer test-access-token');
        expect(r.data, isNull);
      }
    },
  );
  for (final command in LearningCommand.values) {
    test(
      '$command uses existing exact path/body/key and never provider API',
      () async {
        final h = await harness();
        final target = command == LearningCommand.generate
            ? goal.id!
            : command == LearningCommand.materialize
            ? fixtureId(11)
            : fixtureId(10);
        await h.repo.execute(
          LearningMutation(
            command,
            target,
            fixtureId(40),
            assessmentId: fixtureId(1),
          ),
        );
        final r = h.adapter.requests.single;
        final expected = switch (command) {
          LearningCommand.generate => 'goals/$target/learning-plan-jobs',
          LearningCommand.replace => 'plans/$target/replacements',
          LearningCommand.adjust => 'plans/$target/adjustments',
          LearningCommand.materialize => 'plans',
          LearningCommand.confirm => 'plans/$target/confirm',
          LearningCommand.reject => 'plans/$target/reject',
        };
        expect(r.path, expected);
        expect(r.method, 'POST');
        expect(r.headers['Idempotency-Key'], fixtureId(40));
        expect(r.data, switch (command) {
          LearningCommand.generate ||
          LearningCommand.replace ||
          LearningCommand.adjust => {'assessment_id': fixtureId(1)},
          LearningCommand.materialize => {'ai_run_id': target},
          _ => {},
        });
      },
    );
  }
  test(
    'history uses UUID cursor without inventing chronological ordering',
    () async {
      final h = await harness();
      await h.repo.history(goal.id!, cursor: fixtureId(10));
      expect(h.adapter.requests.single.queryParameters, {
        'limit': 20,
        'cursor': fixtureId(10),
      });
    },
  );
  test(
    'readiness rejections remain unavailable; no fabricated positive',
    () async {
      final h = await harness(
        respond: (_) => jsonResponse({
          'detail': {'code': 'managed_provider_unavailable'},
        }, status: 503),
      );
      final ready = await h.repo.readiness(goal.id!);
      expect(ready.ready, isFalse);
      expect(ready.code, 'managed_provider_unavailable');
    },
  );
  for (final status in [401, 403]) {
    test('readiness $status is a permission failure', () async {
      final h = await harness(
        respond: (_) => jsonResponse({
          'detail': {'code': 'forbidden'},
        }, status: status),
      );
      await expectLater(
        h.repo.readiness(goal.id!),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'status', status),
        ),
      );
    });
  }
  for (final field in ['id', 'version']) {
    test('framework $field mismatch blocks reads', () async {
      final f = learningFixture()['framework'];
      f[field] = field == 'id' ? fixtureId(99) : 99;
      final h = await harness(respond: (_) => jsonResponse(f));
      await expectLater(
        h.repo.load(goal, const LearningCheckpoint()),
        throwsA(isA<ApiFailure>()),
      );
      expect(h.adapter.requests.length, 1);
    });
  }
  for (final field in ['task_type', 'status', 'progress', 'duplicate']) {
    test('malformed task $field fails closed', () {
      final f = learningFixture()['draft'];
      switch (field) {
        case 'task_type':
          f['tasks'][0]['task_type'] = 'CHAT';
        case 'status':
          f['tasks'][0]['status'] = 'MADE_UP';
        case 'progress':
          f['tasks'][0]['progress']['answered'] = -1;
        case 'duplicate':
          f['tasks'].add(f['tasks'][0]);
      }
      expect(() => ApiLearningRepository.parsePlan(f), throwsFormatException);
    });
  }
  test('job parser ignores raw private extras and raw generated draft', () {
    final f = learningFixture()['job'];
    f['raw_context'] = 'CANARY';
    f['result']['draft']['secret'] = 'CANARY';
    final job = ApiLearningRepository.parseJob(f);
    expect(job.resultType, 'PLAN_DRAFT');
    expect(job.hasDraft, isTrue);
  });
  test('wrong job identity cannot be restored', () async {
    final f = learningFixture();
    final h = await harness(
      respond: (o) {
        if (o.path.contains('catalog/')) return jsonResponse(f['framework']);
        if (o.path.endsWith('learning-readiness')) {
          return jsonResponse(f['readiness']);
        }
        if (o.path.endsWith('active-plan')) return jsonResponse(null);
        if (o.path.endsWith('/plans')) return jsonResponse([]);
        return jsonResponse({...f['job'], 'id': fixtureId(99)});
      },
    );
    await expectLater(
      h.repo.load(goal, LearningCheckpoint(jobId: fixtureId(11))),
      throwsFormatException,
    );
  });
  test('late job response cannot cross logout', () async {
    final pending = Completer<ResponseBody>();
    final h = await harness(respond: (_) => pending.future);
    final future = h.repo.readiness(goal.id!);
    final assertion = expectLater(future, throwsA(isA<ApiFailure>()));
    await Future<void>.delayed(Duration.zero);
    h.auth.emit(const AuthSnapshot());
    pending.complete(jsonResponse(learningFixture()['readiness']));
    await assertion;
  });
  test(
    'journal stores identities/replay only, scoped per account and goal',
    () async {
      final h = await harness();
      final cp = LearningCheckpoint(
        jobId: fixtureId(11),
        assessmentId: fixtureId(1),
        planId: fixtureId(10),
        pending: LearningMutation(
          LearningCommand.generate,
          goal.id!,
          fixtureId(40),
          assessmentId: fixtureId(1),
        ),
        attempts: 1,
      );
      await h.repo.remember(goal.id!, const LearningCheckpoint(), cp);
      final restored = await ApiLearningRepository(
        h.repo.api,
        LearningJournal(h.prefs, 'learner-1'),
      ).checkpoint(goal.id!);
      expect(restored.pending!.key, fixtureId(40));
      expect(restored.pending!.assessmentId, fixtureId(1));
      expect(restored.attempts, 1);
      expect(
        (await LearningJournal(h.prefs, 'other-user').read(goal.id!)).jobId,
        isNull,
      );
      expect((await h.repo.checkpoint(fixtureId(99))).jobId, isNull);
      final stored = h.prefs.getString(h.prefs.getKeys().single)!;
      for (final secret in [
        'Bearer',
        'summary',
        'tasks',
        'content',
        'token',
        'password',
      ]) {
        expect(stored, isNot(contains(secret)));
      }
    },
  );
  test(
    'corrupt journal fails closed without discarding replay identity',
    () async {
      final h = await harness();
      await h.prefs.setString(
        'iterprep.learning.v1.learner-1.${goal.id}',
        jsonEncode({
          'version': 1,
          'pending': {
            'command': 'generate',
            'target': goal.id,
            'key': 'invalid',
          },
        }),
      );
      await expectLater(h.repo.checkpoint(goal.id!), throwsFormatException);
      expect(h.adapter.requests, isEmpty);
    },
  );
}

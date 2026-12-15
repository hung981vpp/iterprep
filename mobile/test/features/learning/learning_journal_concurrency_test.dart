import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/data/learning_journal.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/learning/learning_providers.dart';
import 'package:iterprep/features/learning/presentation/learning_controller.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';
import '../../support/fake_onboarding_repository.dart';
import 'learning_test_support.dart' show goal, fixtureId, learningFixture;

LearningMutation operation(int key) => LearningMutation(
  LearningCommand.generate,
  goal.id!,
  fixtureId(key),
  assessmentId: fixtureId(1),
);
LearningCheckpoint staged(LearningMutation op) =>
    LearningCheckpoint(pending: op);

class JournalFixture {
  JournalFixture(this.preferences) {
    adapter = ApiAdapter((request) {
      if (request.method == 'POST') {
        posts.add(request);
        return onPost(request);
      }
      final f = learningFixture();
      if (request.path.startsWith('catalog/')) {
        return jsonResponse(f['framework']);
      }
      if (request.path.endsWith('learning-readiness')) {
        return jsonResponse(f['readiness']);
      }
      if (request.path.endsWith('active-plan')) return jsonResponse(null);
      if (request.path.endsWith('/plans')) return jsonResponse([]);
      if (request.path.startsWith('ai/runs/')) {
        return jsonResponse({...f['job'], 'id': request.path.split('/').last});
      }
      throw StateError('Unexpected offline route ${request.path}');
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
  final posts = <RequestOptions>[];
  late final ApiAdapter adapter;
  late final ApiClient api;
  FutureOr<ResponseBody> Function(RequestOptions) onPost = (_) =>
      jsonResponse(learningFixture()['job']);
  ApiLearningRepository repository({
    String user = 'learner-1',
    SharedPreferences? storage,
  }) =>
      ApiLearningRepository(api, LearningJournal(storage ?? preferences, user));
}

Future<JournalFixture> setup() async {
  SharedPreferences.setMockInitialValues({});
  final f = JournalFixture(await SharedPreferences.getInstance());
  addTearDown(f.auth.dispose);
  return f;
}

Future<LearningView> viewWhen(
  ProviderContainer c,
  bool Function(LearningView) ready,
) async {
  final current = c.read(learningControllerProvider);
  if (ready(current)) return current;
  final done = Completer<LearningView>();
  final sub = c.listen(learningControllerProvider, (_, next) {
    if (!done.isCompleted && ready(next)) done.complete(next);
  });
  try {
    return await done.future;
  } finally {
    sub.close();
  }
}

Future<ProviderContainer> controller(ApiLearningRepository repo) async {
  final career = FakeOnboardingRepository()..current = goal;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      learningRepositoryProvider.overrideWithValue(repo),
    ],
  );
  final keep = c.listen(learningControllerProvider, (_, _) {});
  addTearDown(keep.close);
  addTearDown(c.dispose);
  await viewWhen(c, (v) => !v.loading && v.bundle != null);
  return c;
}

class PausedPreferences implements SharedPreferences {
  PausedPreferences(this.delegate);
  final SharedPreferences delegate;
  final entered = Completer<void>(), release = Completer<void>();
  bool pause = true;
  int writes = 0;
  @override
  Future<bool> setString(String key, String value) async {
    writes++;
    if (pause) {
      pause = false;
      entered.complete();
      await release.future;
    }
    return delegate.setString(key, value);
  }

  @override
  Future<void> reload() => delegate.reload();
  @override
  String? getString(String key) => delegate.getString(key);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'two journal instances serialize CAS through delayed storage write',
    () async {
      final f = await setup(), paused = PausedPreferences(f.preferences);
      final a = f.repository(storage: paused), b = f.repository();
      final expected = await a.checkpoint(goal.id!);
      final first = a.remember(goal.id!, expected, staged(operation(40)));
      await paused.entered.future;
      final second = b.remember(goal.id!, expected, staged(operation(41)));
      paused.release.complete();
      expect(await first, isTrue);
      expect(await second, isFalse);
      final saved = await b.checkpoint(goal.id!);
      expect(saved.pending!.key, fixtureId(40));
      expect(saved.revision, 1);
    },
  );
  test(
    'revision rejects stale clean checkpoint after pending state was cleared',
    () async {
      final f = await setup(), repo = f.repository(), op = operation(40);
      final empty = await repo.checkpoint(goal.id!);
      expect(await repo.remember(goal.id!, empty, staged(op)), isTrue);
      final pending = await repo.checkpoint(goal.id!);
      expect(
        await repo.remember(goal.id!, pending, const LearningCheckpoint()),
        isTrue,
      );
      expect(
        await repo.remember(goal.id!, empty, staged(operation(41))),
        isFalse,
      );
      final saved = await repo.checkpoint(goal.id!);
      expect(saved.pending, isNull);
      expect(saved.revision, 2);
    },
  );
  test(
    'same goal rebuild and retry join delayed original acknowledgement',
    () async {
      final f = await setup(),
          sent = Completer<void>(),
          ack = Completer<ResponseBody>();
      f.onPost = (_) {
        sent.complete();
        return ack.future;
      };
      final repo = f.repository(), c = await controller(repo);
      final original = c.read(learningControllerProvider.notifier).generate();
      await sent.future;
      final first = await repo.checkpoint(goal.id!);
      expect(first.attempts, 1);
      c.invalidate(learningControllerProvider);
      await viewWhen(c, (v) => !v.loading && v.checkpoint.pending != null);
      final retry = c.read(learningControllerProvider.notifier).retry();
      await Future<void>.delayed(Duration.zero);
      expect(f.posts.length, 1);
      expect((await repo.checkpoint(goal.id!)).attempts, 1);
      ack.complete(jsonResponse(learningFixture()['job']));
      await original;
      await retry;
      final saved = await repo.checkpoint(goal.id!);
      expect(saved.pending, isNull);
      expect(saved.jobId, fixtureId(11));
      expect(saved.revision, 3);
      expect(
        c.read(learningControllerProvider).checkpoint.jobId,
        fixtureId(11),
      );
      expect(f.posts.single.headers['Idempotency-Key'], first.pending!.key);
    },
  );
  test('repository replacement during request preserves one flight and cumulative reservation', () async {
    final f = await setup(),
        sent = Completer<void>(),
        ack = Completer<ResponseBody>();
    f.onPost = (_) {
      sent.complete();
      return ack.future;
    };
    final a = f.repository(), b = f.repository(), op = operation(40);
    expect(
      await a.remember(goal.id!, const LearningCheckpoint(), staged(op)),
      isTrue,
    );
    final original = a.dispatch(goal.id!, op);
    await sent.future;
    final retry = b.dispatch(goal.id!, op);
    await Future<void>.delayed(Duration.zero);
    expect(f.posts.length, 1);
    expect((await b.checkpoint(goal.id!)).attempts, 1);
    ack.complete(jsonResponse(learningFixture()['job']));
    await original;
    await retry;
    expect((await b.checkpoint(goal.id!)).jobId, fixtureId(11));
    expect(f.posts.length, 1);
  });
  test(
    'three-attempt bound survives real journal/controller recreation',
    () async {
      final f = await setup();
      f.onPost = (_) => jsonResponse({
        'detail': {'code': 'offline_fixture'},
      }, status: 503);
      var repo = f.repository();
      final c = await controller(repo);
      await c.read(learningControllerProvider.notifier).generate();
      final key = f.posts.single.headers['Idempotency-Key'];
      for (var attempt = 2; attempt <= 3; attempt++) {
        repo = f.repository();
        c.updateOverrides([
          careerRepositoryProvider.overrideWithValue(
            FakeOnboardingRepository()..current = goal,
          ),
          learningRepositoryProvider.overrideWithValue(repo),
        ]);
        await viewWhen(
          c,
          (v) => !v.loading && v.checkpoint.attempts == attempt - 1,
        );
        await c.read(learningControllerProvider.notifier).retry();
        expect((await repo.checkpoint(goal.id!)).attempts, attempt);
      }
      c.invalidate(learningControllerProvider);
      await viewWhen(c, (v) => !v.loading && v.checkpoint.attempts == 3);
      await c.read(learningControllerProvider.notifier).retry();
      expect(f.posts.length, 3);
      expect(f.posts.map((r) => r.headers['Idempotency-Key']).toSet(), {key});
      expect(f.posts.map((r) => r.data.toString()).toSet(), {
        '{assessment_id: ${fixtureId(1)}}',
      });
    },
  );
  for (final failure in [false, true]) {
    test(
      'late ${failure ? "rejection" : "acknowledgement"} A cannot overwrite staged B',
      () async {
        final f = await setup(),
            sent = Completer<void>(),
            response = Completer<ResponseBody>();
        f.onPost = (_) {
          sent.complete();
          return response.future;
        };
        final a = f.repository(),
            b = f.repository(),
            opA = operation(40),
            opB = operation(41);
        await a.remember(goal.id!, const LearningCheckpoint(), staged(opA));
        final original = a.dispatch(goal.id!, opA);
        final checked = failure
            ? expectLater(original, throwsA(isA<ApiFailure>()))
            : original;
        await sent.future;
        // Another reconciliation has resolved A and staged B before the original transport returns.
        final reserved = await b.checkpoint(goal.id!);
        expect(
          await b.remember(goal.id!, reserved, const LearningCheckpoint()),
          isTrue,
        );
        final cleared = await b.checkpoint(goal.id!);
        expect(await b.remember(goal.id!, cleared, staged(opB)), isTrue);
        final newer = await b.checkpoint(goal.id!);
        response.complete(
          failure
              ? jsonResponse({
                  'detail': {'code': 'plan_not_draft'},
                }, status: 409)
              : jsonResponse(learningFixture()['job']),
        );
        await checked;
        expect((await b.checkpoint(goal.id!)).sameAs(newer), isTrue);
        expect((await b.checkpoint(goal.id!)).pending!.sameAs(opB), isTrue);
      },
    );
  }
  for (final mismatch in ['key', 'body', 'command', 'target']) {
    test('attempt reservation rejects operation $mismatch mismatch', () async {
      final f = await setup(), repo = f.repository(), op = operation(40);
      await repo.remember(goal.id!, const LearningCheckpoint(), staged(op));
      final saved = await repo.checkpoint(goal.id!);
      final changed = LearningMutation(
        mismatch == 'command' ? LearningCommand.replace : op.command,
        mismatch == 'target' ? fixtureId(99) : op.target,
        mismatch == 'key' ? fixtureId(41) : op.key,
        assessmentId: mismatch == 'body' ? fixtureId(99) : op.assessmentId,
      );
      await repo.dispatch(goal.id!, changed);
      expect(f.posts, isEmpty);
      expect((await repo.checkpoint(goal.id!)).sameAs(saved), isTrue);
    });
  }
  test('navigation disposal allows valid late receipt persistence and restart GET restoration', () async {
    final f = await setup(),
        sent = Completer<void>(),
        ack = Completer<ResponseBody>();
    f.onPost = (_) {
      sent.complete();
      return ack.future;
    };
    final repo = f.repository(),
        career = FakeOnboardingRepository()..current = goal;
    final c = ProviderContainer(
      overrides: [
        careerRepositoryProvider.overrideWithValue(career),
        learningRepositoryProvider.overrideWithValue(repo),
      ],
    );
    final keep = c.listen(learningControllerProvider, (_, _) {});
    await viewWhen(c, (v) => !v.loading && v.bundle != null);
    final pending = c.read(learningControllerProvider.notifier).generate();
    await sent.future;
    keep.close();
    c.dispose();
    ack.complete(jsonResponse(learningFixture()['job']));
    await pending;
    final saved = await repo.checkpoint(goal.id!);
    expect(saved.jobId, fixtureId(11));
    expect(saved.pending, isNull);
    final restored = await controller(f.repository());
    expect(
      restored.read(learningControllerProvider).bundle!.job!.id,
      fixtureId(11),
    );
    expect(f.posts.length, 1);
  });
  test('late receipt stays in its account/goal journal', () async {
    final f = await setup(),
        sent = Completer<void>(),
        ack = Completer<ResponseBody>();
    f.onPost = (_) {
      sent.complete();
      return ack.future;
    };
    final repo = f.repository(), op = operation(40);
    await repo.remember(goal.id!, const LearningCheckpoint(), staged(op));
    final request = repo.dispatch(goal.id!, op);
    await sent.future;
    final other = f.repository(user: 'other-user');
    final otherOp = operation(41);
    await other.remember(goal.id!, const LearningCheckpoint(), staged(otherOp));
    ack.complete(jsonResponse(learningFixture()['job']));
    await request;
    expect((await other.checkpoint(goal.id!)).pending!.sameAs(otherOp), isTrue);
    expect((await repo.checkpoint(fixtureId(98))).pending, isNull);
    expect((await repo.checkpoint(goal.id!)).jobId, fixtureId(11));
  });
  test(
    'a newer reserved attempt is not cleared by an earlier rejection',
    () async {
      final f = await setup(),
          sent = Completer<void>(),
          response = Completer<ResponseBody>();
      f.onPost = (_) {
        sent.complete();
        return response.future;
      };
      final repo = f.repository(), op = operation(40);
      await repo.remember(goal.id!, const LearningCheckpoint(), staged(op));
      final original = repo.dispatch(goal.id!, op);
      final rejected = expectLater(original, throwsA(isA<ApiFailure>()));
      await sent.future;
      final first = await repo.checkpoint(goal.id!);
      expect(
        await repo.remember(
          goal.id!,
          first,
          LearningCheckpoint(pending: op, attempts: 2),
        ),
        isTrue,
      );
      final newer = await repo.checkpoint(goal.id!);
      response.complete(
        jsonResponse({
          'detail': {'code': 'plan_not_draft'},
        }, status: 409),
      );
      await rejected;
      expect((await repo.checkpoint(goal.id!)).sameAs(newer), isTrue);
    },
  );
  test(
    'different operation B waits for A without inheriting A receipt',
    () async {
      final f = await setup(),
          sentA = Completer<void>(),
          sentB = Completer<void>();
      final ackA = Completer<ResponseBody>(), ackB = Completer<ResponseBody>();
      final opA = operation(40),
          opB = operation(41),
          a = f.repository(),
          b = f.repository();
      f.onPost = (request) {
        if (request.headers['Idempotency-Key'] == opA.key) {
          sentA.complete();
          return ackA.future;
        }
        expect(request.headers['Idempotency-Key'], opB.key);
        sentB.complete();
        return ackB.future;
      };
      await a.remember(goal.id!, const LearningCheckpoint(), staged(opA));
      final original = a.dispatch(goal.id!, opA);
      await sentA.future;
      final current = await b.checkpoint(goal.id!);
      await b.remember(goal.id!, current, const LearningCheckpoint());
      final resolved = await b.checkpoint(goal.id!);
      await b.remember(goal.id!, resolved, staged(opB));
      final next = b.dispatch(goal.id!, opB);
      await Future<void>.delayed(Duration.zero);
      expect(f.posts.length, 1);
      ackA.complete(jsonResponse(learningFixture()['job']));
      await original;
      await sentB.future;
      final inFlight = await b.checkpoint(goal.id!);
      expect(inFlight.pending!.sameAs(opB), isTrue);
      expect(inFlight.attempts, 1);
      expect(inFlight.jobId, isNull);
      ackB.complete(
        jsonResponse({...learningFixture()['job'], 'id': fixtureId(12)}),
      );
      await next;
      final saved = await b.checkpoint(goal.id!);
      expect(saved.jobId, fixtureId(12));
      expect(saved.pending, isNull);
      expect(f.posts.length, 2);
    },
  );
  test(
    'legacy v1 journal retains exact pending identity and consumed attempts',
    () async {
      final f = await setup(), op = operation(40), repo = f.repository();
      await f.preferences.setString(
        'iterprep.learning.v1.learner-1.${goal.id}',
        jsonEncode({
          'version': 1,
          'attempts': 2,
          'job_id': null,
          'plan_id': null,
          'assessment_id': null,
          'pending': {
            'command': 'generate',
            'target': op.target,
            'key': op.key,
            'assessment_id': op.assessmentId,
          },
        }),
      );
      final before = await repo.checkpoint(goal.id!);
      expect(before.revision, 0);
      expect(before.attempts, 2);
      expect(before.pending!.sameAs(op), isTrue);
      await repo.dispatch(goal.id!, op);
      expect(f.posts.single.headers['Idempotency-Key'], op.key);
      expect(f.posts.single.data, {'assessment_id': op.assessmentId});
      final after = await repo.checkpoint(goal.id!);
      expect(after.jobId, fixtureId(11));
      expect(after.revision, 2);
    },
  );
}

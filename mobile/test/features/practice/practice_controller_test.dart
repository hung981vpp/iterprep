import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/practice/domain/practice.dart';
import 'package:iterprep/features/practice/presentation/practice_controller.dart';

import 'practice_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('load/reload never generate or issue a hidden replacement', () async {
    final h = await harness(), c = await controller(h);
    await c.read(practiceControllerProvider(scope).notifier).refresh();
    expect(h.posts, isEmpty);
    expect(c.read(practiceControllerProvider(scope)).bundle!.item, isNull);
  });
  for (final blocked in [
    'prerequisite',
    'unusable',
    'superseded',
    'completed',
  ]) {
    test('$blocked blocks new practice mutations', () async {
      final h = await harness();
      switch (blocked) {
        case 'prerequisite':
          h.plan['tasks'][0]['status'] = 'PENDING';
        case 'unusable':
          h.plan['usable'] = false;
        case 'superseded':
          h.plan['status'] = 'SUPERSEDED';
        case 'completed':
          h.plan['tasks'][1]['status'] = 'COMPLETED';
      }
      final c = await controller(h),
          notifier = c.read(practiceControllerProvider(scope).notifier);
      await notifier.act(PracticeCommand.generate, argument: 'STANDARD');
      await notifier.act(PracticeCommand.issue);
      await notifier.act(PracticeCommand.complete);
      expect(h.posts, isEmpty);
    });
  }
  for (final difficulty in ['INTRODUCTORY', 'STANDARD', 'CHALLENGING']) {
    test('explicit $difficulty generation stays queued/review-bound', () async {
      final h = await harness();
      h.f['readiness'] = {
        'ready': false,
        'code': 'practice_bank_unavailable_or_pending_review',
      };
      final c = await controller(h);
      await c
          .read(practiceControllerProvider(scope).notifier)
          .act(PracticeCommand.generate, argument: difficulty);
      expect(h.posts.single.data, {'difficulty': difficulty});
      expect(h.generationCount, 1);
      expect(h.issueCount, 0);
      final b = c.read(practiceControllerProvider(scope)).bundle!;
      expect(b.generation!.status, 'QUEUED');
      expect(b.generation!.ready, isFalse);
      expect(b.item, isNull);
    });
  }
  test('server provider-unavailable response stays safe and does not issue a question', () async {
    final h = await harness();
    h.onPost = (_) => jsonResponse({
      'detail': {'code': 'ai_provider_unavailable', 'message': 'PRIVATE'},
    }, status: 503);
    final c = await controller(h);
    await c
        .read(practiceControllerProvider(scope).notifier)
        .act(PracticeCommand.generate, argument: 'STANDARD');
    expect(
      c.read(practiceControllerProvider(scope)).error,
      contains('AI chưa sẵn sàng'),
    );
    expect(
      c.read(practiceControllerProvider(scope)).error,
      isNot(contains('PRIVATE')),
    );
    expect(h.issueCount, 0);
  });
  test(
    'answer sends stable option identity and uses server feedback only',
    () async {
      final h = await harness(),
          c = await controller(h),
          notifier = c.read(practiceControllerProvider(scope).notifier);
      await notifier.act(PracticeCommand.issue);
      expect(
        c.read(practiceControllerProvider(scope)).bundle!.item!.feedback,
        isNull,
      );
      await notifier.act(PracticeCommand.answer, argument: 'stable-three');
      final b = c.read(practiceControllerProvider(scope)).bundle!;
      expect(b.item!.feedback!.correct, isFalse);
      expect(b.item!.feedback!.selected, 'stable-three');
      expect(b.task.answered, 1);
      expect(h.answerCount, 1);
      expect(h.issueCount, 1);
      expect(h.posts.last.data, {'option_id': 'stable-three'});
      expect(
        h.adapter.requests.any((r) => r.path.contains('assessments')),
        isFalse,
      );
    },
  );
  test('unknown option never reaches backend scoring', () async {
    final h = await harness();
    await h.seed();
    final c = await controller(h);
    await c
        .read(practiceControllerProvider(scope).notifier)
        .act(PracticeCommand.answer, argument: 'A');
    expect(h.posts, isEmpty);
  });
  test(
    'hint displays exact source excerpt but never stores it in journal',
    () async {
      final h = await harness();
      await h.seed();
      final c = await controller(h);
      await c
          .read(practiceControllerProvider(scope).notifier)
          .act(PracticeCommand.hint);
      final v = c.read(practiceControllerProvider(scope));
      expect(v.hint!.text, h.f['hint']['hint']['text']);
      expect(v.bundle!.item!.hintCount, 1);
      expect(h.hintCount, 1);
      for (final key in h.preferences.getKeys()) {
        expect(h.preferences.getString(key), isNot(contains(v.hint!.text)));
      }
    },
  );
  test(
    'history restore performs GET and never exposes an issued answer key',
    () async {
      final h = await harness();
      await h.seed();
      final repo = h.repository(),
          before = await h.repository().checkpoint(scope);
      await repo.remember(scope, before, const PracticeCheckpoint());
      final c = await controller(h);
      await c
          .read(practiceControllerProvider(scope).notifier)
          .selectItem(fixtureId(60));
      expect(
        c.read(practiceControllerProvider(scope)).bundle!.item!.id,
        fixtureId(60),
      );
      expect(h.posts, isEmpty);
    },
  );
  test(
    'withdrawal during fresh preflight blocks answer and hint dispatch',
    () async {
      final h = await harness();
      await h.seed();
      final c = await controller(h);
      h.items[fixtureId(60)]!['evidence_current'] = false;
      await c
          .read(practiceControllerProvider(scope).notifier)
          .act(PracticeCommand.answer, argument: 'stable-six');
      expect(h.posts, isEmpty);
      expect(
        c.read(practiceControllerProvider(scope)).bundle!.item!.current,
        isFalse,
      );
      await c
          .read(practiceControllerProvider(scope).notifier)
          .act(PracticeCommand.hint);
      expect(h.posts, isEmpty);
    },
  );
  test(
    'withdrawal after preflight reconciles server VOID without auto issuance',
    () async {
      final h = await harness();
      await h.seed();
      final c = await controller(h);
      h.onPost = (r) {
        h.items[fixtureId(60)]!['evidence_current'] = false;
        return h.server(r);
      };
      await c
          .read(practiceControllerProvider(scope).notifier)
          .act(PracticeCommand.answer, argument: 'stable-six');
      final v = c.read(practiceControllerProvider(scope));
      expect(v.checkpoint.pending, isNull);
      expect(v.bundle!.item!.status, 'VOID');
      expect(v.bundle!.item!.feedback, isNull);
      expect(h.posts.length, 1);
    },
  );
  test('expired item blocks answer but a replacement still requires explicit issue', () async {
    final h = await harness();
    await h.seed();
    h.items[fixtureId(60)]!['expires_at'] = '2000-01-01T00:00:00Z';
    final c = await controller(h),
        notifier = c.read(practiceControllerProvider(scope).notifier);
    await notifier.act(PracticeCommand.answer, argument: 'stable-six');
    expect(h.posts, isEmpty);
    await notifier.act(PracticeCommand.issue);
    expect(h.posts.length, 1);
    expect(
      c.read(practiceControllerProvider(scope)).bundle!.item!.id,
      fixtureId(61),
    );
  });
  test('server rejects completion until criteria are met; client never infers success', () async {
    final h = await harness(), c = await controller(h);
    await c
        .read(practiceControllerProvider(scope).notifier)
        .act(PracticeCommand.complete);
    final v = c.read(practiceControllerProvider(scope));
    expect(v.bundle!.task.status, 'PENDING');
    expect(v.checkpoint.pending, isNull);
    expect(v.error, contains('Chưa đáp ứng tiêu chí'));
    expect(h.completeCount, 0);
  });
  test(
    'positive practice completion is restored from server PlanView',
    () async {
      final h = await harness();
      h.plan['tasks'][1]['progress'] = {
        'answered': 3,
        'qualifying_answers': 3,
        'correct': 3,
        'accuracy': 1.0,
      };
      final c = await controller(h);
      await c
          .read(practiceControllerProvider(scope).notifier)
          .act(PracticeCommand.complete);
      expect(
        c.read(practiceControllerProvider(scope)).bundle!.task.status,
        'COMPLETED',
      );
      expect(h.completeCount, 1);
    },
  );
  test(
    'STUDY completion does not issue practice or claim measured ability',
    () async {
      final h = await harness();
      h.plan['tasks'][0]['status'] = 'PENDING';
      final c = await controller(h, selected: studyScope);
      await c
          .read(practiceControllerProvider(studyScope).notifier)
          .act(PracticeCommand.complete);
      expect(
        c.read(practiceControllerProvider(studyScope)).bundle!.task.status,
        'COMPLETED',
      );
      expect(h.posts.single.path, 'tasks/${studyScope.taskId}/complete');
    },
  );
  test(
    'REASSESS task prepares navigation without INITIAL or completion POST',
    () async {
      final h = await harness();
      h.plan['tasks'][1]['task_type'] = 'REASSESS';
      final c = await controller(h),
          notifier = c.read(practiceControllerProvider(scope).notifier);
      await notifier.act(PracticeCommand.complete);
      await notifier.act(PracticeCommand.issue);
      await notifier.act(PracticeCommand.generate, argument: 'STANDARD');
      expect(h.posts, isEmpty);
    },
  );
  test('uncertain committed issue retries exact key/body and never creates another item', () async {
    final h = await harness();
    h.onPost = (r) {
      h.server(r);
      throw const ApiFailure('Synthetic transport failure');
    };
    final c = await controller(h),
        notifier = c.read(practiceControllerProvider(scope).notifier);
    await notifier.act(PracticeCommand.issue);
    final key = h.posts.single.headers['Idempotency-Key'];
    expect(
      c.read(practiceControllerProvider(scope)).checkpoint.pending,
      isNotNull,
    );
    expect(h.issueCount, 1);
    h.onPost = null;
    await notifier.retry();
    expect(h.posts.length, 2);
    expect(h.posts.last.headers['Idempotency-Key'], key);
    expect(h.issueCount, 1);
    expect(
      c.read(practiceControllerProvider(scope)).bundle!.item!.id,
      fixtureId(60),
    );
  });
  test('same task rebuild joins in-flight issue and keeps cumulative three-attempt limit', () async {
    final h = await harness(),
        sent = Completer<void>(),
        response = Completer<dynamic>();
    h.onPost = (r) {
      sent.complete();
      return response.future.then((_) => h.server(r));
    };
    final c = await controller(h), provider = practiceControllerProvider(scope);
    final original = c.read(provider.notifier).act(PracticeCommand.issue);
    await sent.future;
    c.invalidate(provider);
    await viewWhen(c, scope, (v) => !v.loading && v.checkpoint.pending != null);
    final retry = c.read(provider.notifier).retry();
    await Future<void>.delayed(Duration.zero);
    expect(h.posts.length, 1);
    response.complete(null);
    await original;
    await retry;
    expect(h.issueCount, 1);
    expect((await h.repository().checkpoint(scope)).pending, isNull);
  });
  test('uncertain operation retains three-attempt bound after controller recreation', () async {
    final h = await harness();
    h.onPost = (_) => jsonResponse({
      'detail': {'code': 'learning_unavailable'},
    }, status: 503);
    final c = await controller(h), provider = practiceControllerProvider(scope);
    await c.read(provider.notifier).act(PracticeCommand.issue);
    final key = h.posts.single.headers['Idempotency-Key'];
    for (var attempt = 2; attempt <= 3; attempt++) {
      c.invalidate(provider);
      await viewWhen(
        c,
        scope,
        (v) => !v.loading && v.checkpoint.pending != null,
      );
      await c.read(provider.notifier).retry();
    }
    c.invalidate(provider);
    await viewWhen(c, scope, (v) => !v.loading && v.checkpoint.attempts == 3);
    await c.read(provider.notifier).retry();
    expect(h.posts.length, 3);
    expect(h.posts.map((p) => p.headers['Idempotency-Key']).toSet(), {key});
  });
  test('account/goal changes isolate a late practice receipt', () async {
    final h = await harness(),
        sent = Completer<void>(),
        response = Completer<dynamic>();
    h.onPost = (r) {
      sent.complete();
      return response.future.then((_) => h.server(r));
    };
    final c = await controller(h), provider = practiceControllerProvider(scope);
    final request = c.read(provider.notifier).act(PracticeCommand.issue);
    await sent.future;
    await c
        .read(goalProvider.notifier)
        .save(
          CareerGoal(
            id: fixtureId(98),
            frameworkId: goal.frameworkId,
            version: 1,
            role: 'Mobile Developer',
            level: 'Fresher',
            technology: 'Flutter',
            isCurrent: true,
          ),
        );
    response.complete(null);
    await request;
    await viewWhen(c, scope, (v) => !v.loading);
    expect(c.read(provider).bundle, isNull);
    expect((await h.repository().checkpoint(scope)).itemId, fixtureId(60));
  });
  for (final failure in [false, true]) {
    test(
      'late ${failure ? "failure" : "receipt"} A cannot clear staged practice B',
      () async {
        final h = await harness(),
            sent = Completer<void>(),
            response = Completer<dynamic>();
        h.onPost = (r) {
          sent.complete();
          return response.future.then(
            (_) => failure
                ? jsonResponse({
                    'detail': {'code': 'invalid_option'},
                  }, status: 422)
                : h.server(r),
          );
        };
        final repo = h.repository(),
            a = PracticeMutation(
              PracticeCommand.issue,
              scope.taskId,
              fixtureId(80),
            ),
            b = PracticeMutation(
              PracticeCommand.generate,
              scope.taskId,
              fixtureId(81),
              argument: 'STANDARD',
            );
        await repo.remember(
          scope,
          const PracticeCheckpoint(),
          PracticeCheckpoint(pending: a),
        );
        final pending = repo.dispatch(scope, a);
        final checked = failure
            ? expectLater(pending, throwsA(isA<ApiFailure>()))
            : pending;
        await sent.future;
        final old = await repo.checkpoint(scope);
        await repo.remember(scope, old, const PracticeCheckpoint());
        final clean = await repo.checkpoint(scope);
        await repo.remember(scope, clean, PracticeCheckpoint(pending: b));
        final newer = await repo.checkpoint(scope);
        response.complete(null);
        await checked;
        expect((await repo.checkpoint(scope)).sameAs(newer), isTrue);
      },
    );
  }
  for (final command in [
    PracticeCommand.answer,
    PracticeCommand.hint,
    PracticeCommand.report,
  ]) {
    test(
      'uncertain $command replays after restart without a second business mutation',
      () async {
        final h = await harness();
        await h.seed();
        h.onPost = (r) {
          h.server(r);
          throw const ApiFailure('Synthetic lost acknowledgement');
        };
        final c = await controller(h),
            provider = practiceControllerProvider(scope);
        final arg = command == PracticeCommand.answer
            ? 'stable-six'
            : command == PracticeCommand.report
            ? practiceReports.first
            : null;
        await c.read(provider.notifier).act(command, argument: arg);
        final first = h.posts.single;
        c.invalidate(provider);
        await viewWhen(
          c,
          scope,
          (v) => !v.loading && v.checkpoint.pending != null,
        );
        h.onPost = null;
        await c.read(provider.notifier).retry();
        expect(
          h.posts.last.headers['Idempotency-Key'],
          first.headers['Idempotency-Key'],
        );
        expect(h.posts.last.data, first.data);
        expect(h.answerCount, command == PracticeCommand.answer ? 1 : 0);
        expect(h.hintCount, command == PracticeCommand.hint ? 1 : 0);
        expect(h.reportCount, command == PracticeCommand.report ? 1 : 0);
        expect(c.read(provider).checkpoint.pending, isNull);
      },
    );
  }
  test(
    'STUDY completion replay succeeds after task is already completed',
    () async {
      final h = await harness();
      h.plan['tasks'][0]['status'] = 'PENDING';
      h.onPost = (r) {
        h.server(r);
        throw const ApiFailure('Synthetic lost completion acknowledgement');
      };
      final c = await controller(h, selected: studyScope),
          provider = practiceControllerProvider(studyScope);
      await c.read(provider.notifier).act(PracticeCommand.complete);
      expect(h.completeCount, 1);
      c.invalidate(provider);
      await viewWhen(
        c,
        studyScope,
        (v) => !v.loading && v.checkpoint.pending != null,
      );
      h.onPost = null;
      await c.read(provider.notifier).retry();
      expect(h.completeCount, 1);
      expect(c.read(provider).checkpoint.pending, isNull);
      expect(c.read(provider).bundle!.task.status, 'COMPLETED');
    },
  );
  test(
    'hint receipt survives a controller rebuild through shared single-flight',
    () async {
      final h = await harness();
      await h.seed();
      final sent = Completer<void>(), ack = Completer<dynamic>();
      h.onPost = (r) {
        sent.complete();
        return ack.future.then((_) => h.server(r));
      };
      final c = await controller(h),
          provider = practiceControllerProvider(scope);
      final first = c.read(provider.notifier).act(PracticeCommand.hint);
      await sent.future;
      c.invalidate(provider);
      await viewWhen(
        c,
        scope,
        (v) => !v.loading && v.checkpoint.pending != null,
      );
      final retry = c.read(provider.notifier).retry();
      await Future<void>.delayed(Duration.zero);
      expect(h.posts.length, 1);
      ack.complete(null);
      await first;
      await retry;
      expect(h.hintCount, 1);
      expect(c.read(provider).hint!.text, h.f['hint']['hint']['text']);
    },
  );
}

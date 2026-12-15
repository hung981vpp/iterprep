import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/learning/learning_providers.dart';
import 'package:iterprep/features/learning/presentation/learning_controller.dart';

import '../../support/fake_onboarding_repository.dart';
import 'learning_test_support.dart';

Future<ProviderContainer> mounted(LearningFake repo) async {
  final career = FakeOnboardingRepository()..current = goal;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      learningRepositoryProvider.overrideWithValue(repo),
    ],
  );
  final sub = c.listen(learningControllerProvider, (_, _) {});
  addTearDown(sub.close);
  addTearDown(c.dispose);
  await Future<void>.delayed(const Duration(milliseconds: 10));
  return c;
}

void main() {
  test(
    'startup is GET-only and unavailable readiness never emits generation',
    () async {
      final r = LearningFake()..unavailable();
      final c = await mounted(r);
      await c.read(learningControllerProvider.notifier).generate();
      expect(r.commands, isEmpty);
      expect(
        c.read(learningControllerProvider).bundle!.readiness.ready,
        isFalse,
      );
    },
  );
  test(
    'explicit generation freezes evidence and durable request before send',
    () async {
      final r = LearningFake();
      final c = await mounted(r);
      await c.read(learningControllerProvider.notifier).generate();
      final op = r.commands.single;
      expect(op.command, LearningCommand.generate);
      expect(op.assessmentId, fixtureId(1));
      expect(op.target, goal.id);
      expect(RegExp(r'^[0-9a-f-]{36}$').hasMatch(op.key), isTrue);
      expect(r.writes.first.pending!.key, op.key);
      expect(r.writes[1].attempts, 1);
      expect(r.checkpoints[goal.id]!.jobId, fixtureId(11));
      expect(r.checkpoints[goal.id]!.pending, isNull);
      expect(c.read(learningControllerProvider).bundle!.job!.status, 'QUEUED');
      expect(r.readyReads, 1);
    },
  );
  test(
    'evidence changed after rendering is rejected before generation',
    () async {
      final r = LearningFake()..changeEvidence = true;
      final c = await mounted(r);
      await c.read(learningControllerProvider.notifier).generate();
      expect(r.commands, isEmpty);
      expect(c.read(learningControllerProvider).error, contains('bằng chứng'));
    },
  );
  test(
    'storage failure never sends a mutation or loses pending protection',
    () async {
      final r = LearningFake()..failSave = true;
      final c = await mounted(r);
      await c.read(learningControllerProvider.notifier).generate();
      expect(r.commands, isEmpty);
      expect(c.read(learningControllerProvider).needsSync, isTrue);
    },
  );
  test(
    'uncertain network request retries same body/key with persisted bound',
    () async {
      final r = LearningFake()..networkFailure();
      final c = await mounted(r);
      final controller = c.read(learningControllerProvider.notifier);
      await controller.generate();
      await controller.retry();
      await controller.retry();
      await controller.retry();
      expect(r.commands.length, 3);
      expect(r.commands.map((o) => o.key).toSet().length, 1);
      expect(r.commands.map((o) => o.assessmentId).toSet(), {fixtureId(1)});
      expect(c.read(learningControllerProvider).checkpoint.attempts, 3);
      expect(
        c.read(learningControllerProvider).error,
        isNot(contains('PRIVATE')),
      );
      await controller.refresh();
      await controller.retry();
      expect(r.commands.length, 3);
    },
  );
  test(
    'restart restores uncertain mutation but never automatically resends',
    () async {
      final r = LearningFake()..pending();
      final c = await mounted(r);
      expect(r.commands, isEmpty);
      expect(
        c.read(learningControllerProvider).checkpoint.pending!.key,
        fixtureId(40),
      );
      await c.read(learningControllerProvider.notifier).retry();
      expect(r.commands.single.key, fixtureId(40));
    },
  );
  test(
    'definitive conflict reconciles without keeping pending retry',
    () async {
      final r = LearningFake()
        ..commandError = const ApiFailure(
          'PRIVATE',
          code: 'plan_adjustment_required',
          statusCode: 409,
        );
      final c = await mounted(r);
      await c.read(learningControllerProvider.notifier).generate();
      expect(c.read(learningControllerProvider).checkpoint.pending, isNull);
      expect(r.loads, greaterThanOrEqualTo(2));
      expect(
        c.read(learningControllerProvider).error,
        contains('đã có lộ trình'),
      );
      expect(r.commands.length, 1);
    },
  );
  test('materialization is explicit and not activation', () async {
    final r = LearningFake()
      ..job = LearningJob(
        fixtureId(11),
        'SUCCEEDED',
        'PLAN',
        resultType: 'PLAN_DRAFT',
      );
    r.checkpoints[goal.id!] = LearningCheckpoint(
      jobId: fixtureId(11),
      assessmentId: fixtureId(1),
    );
    final c = await mounted(r);
    expect(r.commands, isEmpty);
    await c.read(learningControllerProvider.notifier).materialize();
    expect(r.commands.single.command, LearningCommand.materialize);
    expect(
      c.read(learningControllerProvider).bundle!.selected!.status,
      'DRAFT',
    );
    expect(r.active, isNull);
  });
  test(
    'confirm rechecks exact draft and does not accept changed state',
    () async {
      final r = LearningFake()..selected = planFixture();
      final c = await mounted(r);
      r.selected = planFixture(state: 'REJECTED');
      await c
          .read(learningControllerProvider.notifier)
          .transition(fixtureId(10), 1, LearningCommand.confirm);
      expect(r.commands, isEmpty);
      expect(c.read(learningControllerProvider).error, contains('bằng chứng'));
    },
  );
  test(
    'confirm receipt is reconciled via current GET rather than assumed active',
    () async {
      final r = LearningFake()..selected = planFixture();
      final c = await mounted(r);
      await c
          .read(learningControllerProvider.notifier)
          .transition(fixtureId(10), 1, LearningCommand.confirm);
      expect(r.planReads, 1);
      expect(r.commands.single.command, LearningCommand.confirm);
      expect(r.loads, greaterThan(1));
      expect(
        c.read(learningControllerProvider).bundle!.active!.status,
        'ACTIVE',
      );
    },
  );
  test('stale active replacement keeps exact parent and requires current readiness', () async {
    final r = LearningFake()
      ..active = planFixture(state: 'ACTIVE', usable: false);
    final c = await mounted(r);
    await c
        .read(learningControllerProvider.notifier)
        .generate(replacement: true);
    expect(r.commands.single.command, LearningCommand.replace);
    expect(r.commands.single.target, fixtureId(10));
    expect(r.active!.status, 'ACTIVE');
  });
  test('duplicate click while receipt pending sends only once', () async {
    final r = LearningFake()..commandWait = Completer<LearningReceipt>();
    final c = await mounted(r);
    final controller = c.read(learningControllerProvider.notifier);
    final first = controller.generate();
    await Future<void>.delayed(Duration.zero);
    await controller.generate();
    expect(r.commands.length, 1);
    r.commandWait!.complete(
      LearningReceipt(job: LearningJob(fixtureId(11), 'QUEUED', 'PLAN')),
    );
    await first;
  });
  test('late response for previous goal is isolated', () async {
    final r = LearningFake()..commandWait = Completer<LearningReceipt>();
    final c = await mounted(r);
    final first = c.read(learningControllerProvider.notifier).generate();
    await Future<void>.delayed(Duration.zero);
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
    await Future<void>.delayed(Duration.zero);
    r.commandWait!.complete(
      LearningReceipt(job: LearningJob(fixtureId(11), 'QUEUED', 'PLAN')),
    );
    await first;
    expect(c.read(learningControllerProvider).checkpoint.jobId, isNull);
    expect(r.checkpoints[goal.id]!.jobId, fixtureId(11));
  });
  test(
    'repository/account change invalidates delayed generation preflight',
    () async {
      final r = LearningFake()..readinessWait = Completer<LearningReadiness>();
      final c = await mounted(r);
      final pending = c.read(learningControllerProvider.notifier).generate();
      await Future<void>.delayed(Duration.zero);
      c.updateOverrides([
        careerRepositoryProvider.overrideWithValue(
          FakeOnboardingRepository()..current = goal,
        ),
        learningRepositoryProvider.overrideWithValue(LearningFake()),
      ]);
      await Future<void>.delayed(Duration.zero);
      r.readinessWait!.complete(
        LearningReadiness(true, 'ready', assessmentId: fixtureId(1)),
      );
      await pending;
      expect(r.commands, isEmpty);
    },
  );
  test('unconsumed draft blocks duplicate generation until reviewed', () async {
    final r = LearningFake()
      ..job = LearningJob(
        fixtureId(11),
        'SUCCEEDED',
        'PLAN',
        resultType: 'PLAN_DRAFT',
      );
    final c = await mounted(r);
    await c.read(learningControllerProvider.notifier).generate();
    expect(r.commands, isEmpty);
  });
  test(
    'stale draft can be explicitly rejected without being confirmed',
    () async {
      final r = LearningFake()..selected = planFixture(usable: false);
      final c = await mounted(r);
      final controller = c.read(learningControllerProvider.notifier);
      await controller.transition(fixtureId(10), 1, LearningCommand.confirm);
      expect(r.commands, isEmpty);
      await controller.transition(fixtureId(10), 1, LearningCommand.reject);
      expect(r.commands.single.command, LearningCommand.reject);
      expect(r.selected!.status, 'REJECTED');
    },
  );
  test(
    'rejected materialized draft does not permanently block a fresh request',
    () async {
      final r = LearningFake()
        ..selected = planFixture(state: 'REJECTED')
        ..job = LearningJob(
          fixtureId(11),
          'SUCCEEDED',
          'PLAN',
          resultType: 'PLAN_DRAFT',
        );
      final c = await mounted(r);
      await c.read(learningControllerProvider.notifier).generate();
      expect(r.commands.single.command, LearningCommand.generate);
    },
  );
  test('immutable confirmation receipt does not overwrite concurrent current state', () async {
    final r = LearningFake()
      ..selected = planFixture()
      ..commandWait = Completer<LearningReceipt>();
    final c = await mounted(r);
    final result = c
        .read(learningControllerProvider.notifier)
        .transition(fixtureId(10), 1, LearningCommand.confirm);
    await Future<void>.delayed(Duration.zero);
    r.selected = planFixture(state: 'SUPERSEDED');
    r.commandWait!.complete(
      LearningReceipt(plan: planFixture(state: 'ACTIVE')),
    );
    await result;
    expect(
      c.read(learningControllerProvider).bundle!.selected!.status,
      'SUPERSEDED',
    );
  });
}

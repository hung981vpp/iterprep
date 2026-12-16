import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assessment/domain/reassessment.dart';
import 'package:iterprep/features/assessment/presentation/reassessment_controller.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/data/learning_journal.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/learning/learning_providers.dart';
import 'package:iterprep/features/learning/presentation/learning_controller.dart';

import '../../support/fake_onboarding_repository.dart';
import 'reassessment_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final provider = reassessmentControllerProvider(loopScope);
  test(
    'no automatic start, issue, completion or adjustment during restoration',
    () async {
      final h = await loopHarness(), c = await loopController(h);
      expect(c.read(provider).bundle!.ready, true);
      expect(h.posts, isEmpty);
      await c.read(provider.notifier).refresh();
      expect(h.posts, isEmpty);
    },
  );
  for (final block in [
    'prerequisite',
    'plan',
    'usable',
    'active-plan',
    'pool',
    'foreign',
  ]) {
    test('$block blocks explicit REASSESS start', () async {
      final h = await loopHarness();
      if (block == 'prerequisite') h.plan['tasks'][1]['status'] = 'PENDING';
      if (block == 'plan') h.plan['status'] = 'SUPERSEDED';
      if (block == 'usable') h.plan['usable'] = false;
      if (block == 'pool') h.readinessCode = 'candidate_coverage_insufficient';
      if (block == 'active-plan') {
        h.onGet = (r) =>
            r.path.endsWith('/active-plan') ? jsonResponse(null) : null;
      }
      if (block == 'foreign') h.add(mode: 'INITIAL');
      final c = await loopController(h);
      await c.read(provider.notifier).act(ReassessmentAction.start);
      expect(h.posts, isEmpty);
    });
  }
  test('explicit start, stable option answer, server comparison and milestone completion', () async {
    final h = await loopHarness(),
        c = await loopController(h),
        ctrl = c.read(provider.notifier);
    await ctrl.act(ReassessmentAction.start);
    expect(h.starts, 1);
    expect(c.read(provider).bundle!.record!.identity.mode, 'REASSESS');
    await ctrl.act(ReassessmentAction.answer, option: 'not-an-option');
    expect(h.answers, 0);
    await ctrl.act(ReassessmentAction.answer, option: 'option-y');
    expect(h.answers, 1);
    expect(
      c.read(provider).bundle!.record!.comparison!.skills.first.after,
      0.25,
    );
    await ctrl.act(ReassessmentAction.complete);
    expect(h.completions, 1);
    expect(c.read(provider).bundle!.task.reassessmentId, fixtureId(70));
  });
  test('old temporal-ineligible comparison stays historical and cannot complete milestone', () async {
    final h = await loopHarness();
    await h.pin(state: 'COMPLETED');
    h.completeError = 'learning_reassessment_temporal_ineligible';
    final c = await loopController(h);
    expect(c.read(provider).bundle!.record!.comparison, isNotNull);
    await c.read(provider.notifier).act(ReassessmentAction.complete);
    expect(h.completions, 0);
    expect(c.read(provider).checkpoint.pending, isNull);
    expect(c.read(provider).bundle!.record!.comparison, isNotNull);
    expect(c.read(provider).bundle!.task.reassessmentId, isNull);
  });
  for (final a in [
    ReassessmentAction.start,
    ReassessmentAction.answer,
    ReassessmentAction.complete,
  ]) {
    test(
      'uncertain $a survives restart with same key/body and one business result',
      () async {
        final h = await loopHarness();
        if (a != ReassessmentAction.start) {
          await h.pin(
            state: a == ReassessmentAction.complete ? 'COMPLETED' : 'ACTIVE',
          );
        }
        final c = await loopController(h);
        h.onPost = (r) {
          h.post(r);
          throw const ApiFailure('Synthetic lost acknowledgement');
        };
        await c
            .read(provider.notifier)
            .act(a, option: a == ReassessmentAction.answer ? 'option-x' : null);
        expect(c.read(provider).checkpoint.pending, isNotNull);
        final first = h.posts.single;
        c.invalidate(provider);
        await loopView(c, (v) => !v.loading);
        h.onPost = null;
        await c.read(provider.notifier).retry();
        expect(
          h.posts.last.headers['Idempotency-Key'],
          first.headers['Idempotency-Key'],
        );
        expect(h.posts.last.data, first.data);
        expect(h.starts, a == ReassessmentAction.start ? 1 : 0);
        expect(h.answers, a == ReassessmentAction.answer ? 1 : 0);
        expect(h.completions, a == ReassessmentAction.complete ? 1 : 0);
        expect(c.read(provider).checkpoint.pending, isNull);
      },
    );
  }
  test(
    'controller rebuild joins start single-flight with delayed acknowledgement',
    () async {
      final h = await loopHarness(),
          sent = Completer<void>(),
          ack = Completer<void>();
      h.onPost = (r) {
        sent.complete();
        return ack.future.then((_) => h.post(r));
      };
      final c = await loopController(h),
          first = c.read(provider.notifier).act(ReassessmentAction.start);
      await sent.future;
      c.invalidate(provider);
      await loopView(c, (v) => !v.loading && v.checkpoint.pending != null);
      final retry = c.read(provider.notifier).retry();
      await Future<void>.delayed(Duration.zero);
      expect(h.posts.length, 1);
      ack.complete();
      await first;
      await retry;
      expect(h.starts, 1);
      expect(c.read(provider).checkpoint.pending, isNull);
    },
  );
  test(
    'three cumulative attempts survive controller/repository recreation',
    () async {
      final h = await loopHarness();
      h.onPost = (_) => h.failure('assessment_unavailable', status: 503);
      final c = await loopController(h);
      await c.read(provider.notifier).act(ReassessmentAction.start);
      final key = h.posts.single.headers['Idempotency-Key'];
      for (var i = 0; i < 3; i++) {
        c.invalidate(provider);
        await loopView(c, (v) => !v.loading);
        await c.read(provider.notifier).retry();
      }
      expect(h.posts.length, 3);
      expect(h.posts.every((r) => r.headers['Idempotency-Key'] == key), true);
      expect(c.read(provider).checkpoint.attempts, 3);
    },
  );
  for (final fail in [false, true]) {
    test(
      'late ${fail ? 'rejection' : 'ACK'} A cannot overwrite staged B',
      () async {
        final h = await loopHarness(),
            repo = h.repository(),
            sent = Completer<void>(),
            ack = Completer<void>();
        h.onPost = (r) {
          sent.complete();
          return ack.future.then(
            (_) => fail ? h.failure('assessment_already_open') : h.post(r),
          );
        };
        final a = ReassessmentMutation(
              ReassessmentAction.start,
              loopScope.goalId,
              fixtureId(80),
            ),
            b = ReassessmentMutation(
              ReassessmentAction.start,
              loopScope.goalId,
              fixtureId(81),
            );
        await repo.remember(
          loopScope,
          const ReassessmentCheckpoint(),
          ReassessmentCheckpoint(pending: a),
        );
        final first = repo.dispatch(loopScope, a);
        final result = fail
            ? expectLater(first, throwsA(isA<ApiFailure>()))
            : first;
        await sent.future;
        final cp = await repo.checkpoint(loopScope);
        await repo.remember(
          loopScope,
          cp,
          ReassessmentCheckpoint(pending: b, attempts: 1),
        );
        final latest = await repo.checkpoint(loopScope);
        ack.complete();
        await result;
        expect((await repo.checkpoint(loopScope)).sameAs(latest), true);
      },
    );
  }
  test('definitive already-open rejection reconciles current REASSESS without retrying start', () async {
    final h = await loopHarness();
    h.onPost = (_) {
      h.add();
      return h.failure('assessment_already_open');
    };
    final c = await loopController(h);
    await c.read(provider.notifier).act(ReassessmentAction.start);
    expect(c.read(provider).checkpoint.pending, isNull);
    expect(c.read(provider).bundle!.record!.session.id, fixtureId(70));
    expect(h.posts.length, 1);
  });
  test('goal change during in-flight start isolates late receipt in original scope', () async {
    final h = await loopHarness(),
        sent = Completer<void>(),
        ack = Completer<void>();
    h.onPost = (r) {
      sent.complete();
      return ack.future.then((_) => h.post(r));
    };
    final c = await loopController(h),
        first = c.read(provider.notifier).act(ReassessmentAction.start);
    await sent.future;
    await c
        .read(goalProvider.notifier)
        .save(
          CareerGoal(
            id: fixtureId(99),
            frameworkId: goal.frameworkId,
            version: 1,
            role: 'Mobile',
            level: 'Fresher',
            technology: 'Flutter',
            isCurrent: true,
          ),
        );
    ack.complete();
    await first;
    await loopView(c, (v) => !v.loading);
    expect(c.read(provider).bundle, isNull);
    expect(
      (await h.repository().checkpoint(loopScope)).sessionId,
      fixtureId(70),
    );
  });
  test('pause/resume/cancel keep exact session and do not start another assessment', () async {
    final h = await loopHarness();
    await h.pin();
    final c = await loopController(h), ctrl = c.read(provider.notifier);
    await ctrl.act(ReassessmentAction.pause);
    expect(c.read(provider).bundle!.record!.session.status, 'PAUSED');
    await ctrl.act(ReassessmentAction.resume);
    await ctrl.act(ReassessmentAction.cancel);
    expect(c.read(provider).bundle!.record!.session.status, 'CANCELLED');
    expect(h.starts, 0);
    expect(h.posts.every((r) => r.path.contains(fixtureId(70))), true);
  });
  test(
    'plan withdrawal before mutation prevents answer; no fallback to INITIAL',
    () async {
      final h = await loopHarness();
      await h.pin();
      final c = await loopController(h);
      h.plan['usable'] = false;
      await c
          .read(provider.notifier)
          .act(ReassessmentAction.answer, option: 'option-y');
      expect(h.posts, isEmpty);
      expect(c.read(provider).bundle!.plan.usable, false);
    },
  );
  test('temporal-ineligible historical reassessment permits explicit new independent start', () async {
    final h = await loopHarness();
    await h.pin(state: 'COMPLETED');
    h.completeError = 'learning_reassessment_temporal_ineligible';
    final c = await loopController(h);
    await c.read(provider.notifier).act(ReassessmentAction.complete);
    expect(h.starts, 0);
    expect(h.sessions[fixtureId(70)]!['status'], 'COMPLETED');
    await c.read(provider.notifier).act(ReassessmentAction.start);
    expect(h.starts, 1);
    expect(c.read(provider).bundle!.record!.session.id, fixtureId(71));
    expect(h.sessions[fixtureId(70)]!['status'], 'COMPLETED');
    expect(h.posts.last.data, {
      'goal_id': goal.id,
      'mode': 'REASSESS',
      'baseline_id': loopScope.baselineId,
    });
  });
  test('ADJUST requires server completed milestone pin; never inferred from comparison', () async {
    final h = await loopHarness();
    expect(adjustmentEvidence(ApiLearningRepository.parsePlan(h.plan)), isNull);
    h.plan['tasks'][2]['status'] = 'COMPLETED';
    expect(adjustmentEvidence(ApiLearningRepository.parsePlan(h.plan)), isNull);
    h.plan['tasks'][2]['reassessment_id'] = fixtureId(70);
    expect(
      adjustmentEvidence(ApiLearningRepository.parsePlan(h.plan)),
      fixtureId(70),
    );
    h.plan['usable'] = false;
    expect(adjustmentEvidence(ApiLearningRepository.parsePlan(h.plan)), isNull);
  });
  test('ADJUST reuses Learning journal, stable replay, draft restoration and no auto-confirm', () async {
    final h = await loopHarness();
    h.plan['tasks'][2]['status'] = 'COMPLETED';
    h.plan['tasks'][2]['reassessment_id'] = fixtureId(70);
    final career = FakeOnboardingRepository()..current = goal;
    final c = ProviderContainer(
      overrides: [
        careerRepositoryProvider.overrideWithValue(career),
        learningRepositoryProvider.overrideWithValue(
          ApiLearningRepository(
            h.h.api,
            LearningJournal(h.h.preferences, 'learner-1'),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    final p = learningControllerProvider;
    c.listen(p, (_, _) {});
    Future<void> loaded() async {
      for (var i = 0; i < 100; i++) {
        if (!c.read(p).loading) return;
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      fail('Learning load failed');
    }

    await loaded();
    h.onPost = (r) {
      h.post(r);
      throw const ApiFailure('Synthetic lost ADJUST ACK');
    };
    await c.read(p.notifier).adjust();
    expect(h.adjustments, 1);
    final first = h.posts.single;
    c.invalidate(p);
    await loaded();
    h.onPost = null;
    await c.read(p.notifier).retry();
    expect(h.adjustments, 1);
    expect(h.posts.last.data, {'assessment_id': fixtureId(70)});
    expect(
      h.posts.last.headers['Idempotency-Key'],
      first.headers['Idempotency-Key'],
    );
    expect(c.read(p).bundle!.job!.kind, 'ADJUST');
    expect(h.posts.any((r) => r.path.endsWith('/confirm')), false);
  });
}

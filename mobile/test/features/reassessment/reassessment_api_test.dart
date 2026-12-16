import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/features/assessment/data/api_reassessment_repository.dart';
import 'package:iterprep/features/assessment/domain/reassessment.dart';

import 'reassessment_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'exact mode/baseline readiness and server plan/task pins; GET only',
    () async {
      final h = await loopHarness(), repo = h.repository();
      final b = await repo.load(
        goal,
        loopScope,
        const ReassessmentCheckpoint(),
      );
      expect(b.ready, true);
      expect(b.task.id, loopScope.taskId);
      expect(b.plan.assessmentId, loopScope.baselineId);
      expect(h.posts, isEmpty);
      final request = h.h.adapter.requests.singleWhere(
        (r) => r.path.endsWith('assessment-readiness'),
      );
      expect(request.queryParameters, {
        'mode': 'REASSESS',
        'baseline_id': loopScope.baselineId,
      });
      expect(request.headers['Authorization'], 'Bearer test-access-token');
    },
  );
  test(
    'explicit start persists exact REASSESS request and receipt identity',
    () async {
      final h = await loopHarness(),
          repo = h.repository(),
          op = ReassessmentMutation(
            ReassessmentAction.start,
            loopScope.goalId,
            fixtureId(80),
          );
      await repo.remember(
        loopScope,
        const ReassessmentCheckpoint(),
        ReassessmentCheckpoint(pending: op),
      );
      await repo.dispatch(loopScope, op);
      expect(h.posts.single.data, {
        'goal_id': loopScope.goalId,
        'mode': 'REASSESS',
        'baseline_id': loopScope.baselineId,
      });
      expect(h.posts.single.headers['Idempotency-Key'], fixtureId(80));
      final cp = await repo.checkpoint(loopScope);
      expect(cp.sessionId, fixtureId(70));
      expect(cp.pending, isNull);
    },
  );
  for (final mismatch in ['INITIAL', 'baseline', 'missing']) {
    test(
      'start ACK $mismatch keeps uncertain key rather than guessing identity',
      () async {
        final h = await loopHarness(),
            repo = h.repository(),
            op = ReassessmentMutation(
              ReassessmentAction.start,
              loopScope.goalId,
              fixtureId(80),
            );
        h.onPost = (r) {
          final result = h.post(r);
          if (mismatch == 'missing') {
            h.historyVisible = false;
          } else if (mismatch == 'INITIAL') {
            h.entries.single['mode'] = 'INITIAL';
            h.entries.single['baseline_id'] = null;
          } else {
            h.entries.single['baseline_id'] = fixtureId(99);
          }
          return result;
        };
        await repo.remember(
          loopScope,
          const ReassessmentCheckpoint(),
          ReassessmentCheckpoint(pending: op),
        );
        await expectLater(repo.dispatch(loopScope, op), throwsA(anything));
        expect((await repo.checkpoint(loopScope)).pending!.sameAs(op), true);
        expect(h.starts, 1);
      },
    );
  }
  for (final field in ['goal', 'baseline', 'task', 'framework']) {
    test('load rejects changed $field without POST', () async {
      final h = await loopHarness();
      if (field == 'goal') h.plan['goal_id'] = fixtureId(99);
      if (field == 'baseline') h.plan['assessment_id'] = fixtureId(99);
      if (field == 'task') h.plan['tasks'][2]['task_type'] = 'PRACTICE';
      if (field == 'framework') h.h.f['framework']['version'] = 99;
      await expectLater(
        h.repository().load(goal, loopScope, const ReassessmentCheckpoint()),
        throwsA(anything),
      );
      expect(h.posts, isEmpty);
    });
  }
  test(
    'current INITIAL is foreign and cannot be substituted for REASSESS',
    () async {
      final h = await loopHarness();
      h.add(mode: 'INITIAL');
      final b = await h.repository().load(
        goal,
        loopScope,
        const ReassessmentCheckpoint(),
      );
      expect(b.foreignSession, true);
      expect(b.record, isNull);
      expect(h.posts, isEmpty);
    },
  );
  test(
    'history paginates exact raw UUID cursor and validates mode/baseline',
    () async {
      final h = await loopHarness();
      h.add(state: 'COMPLETED');
      await h.repository().history(goal.id!, cursor: fixtureId(91));
      expect(h.h.adapter.requests.last.queryParameters, {
        'limit': 20,
        'cursor': fixtureId(91),
      });
      h.entries.single['baseline_id'] = null;
      await expectLater(
        h.repository().history(goal.id!),
        throwsFormatException,
      );
    },
  );
  test('identity lookup follows history pages for exact pinned ID', () async {
    final h = await loopHarness();
    await h.pin(state: 'COMPLETED');
    for (var n = 100; n < 121; n++) {
      h.add(state: 'CANCELLED', id: n, current: false);
    }
    h.entries.sort((a, b) => (b['id'] as String).compareTo(a['id'] as String));
    final r = await h.repository().record(goal.id!, fixtureId(70));
    expect(r.identity.baselineId, loopScope.baselineId);
    expect(
      h.h.adapter.requests.where((r) => r.path.endsWith('/assessments')).length,
      2,
    );
  });
  test('comparison values are returned verbatim, never recalculated or percentages', () async {
    final h = await loopHarness();
    h.add(state: 'COMPLETED');
    h.f['comparison']['skills'][0]['delta_theta'] = 0.123;
    final r = await h.repository().record(goal.id!, fixtureId(70));
    expect(r.comparison!.skills.first.delta, 0.123);
  });
  for (final code in [
    'comparison_scope_or_scale_mismatch',
    'comparison_evidence_unavailable',
    'comparison_target_version_mismatch',
  ]) {
    test('comparison $code is an explicit unavailable state', () async {
      final h = await loopHarness();
      h.add(state: 'COMPLETED');
      h.comparisonError = code;
      final r = await h.repository().record(goal.id!, fixtureId(70));
      expect(r.comparison, isNull);
      expect(r.comparisonCode, code);
    });
  }
  test(
    'unpublished completed session never fetches or renders comparison',
    () async {
      final h = await loopHarness();
      h.add(state: 'COMPLETED');
      h.sessions[fixtureId(70)]!['result_available'] = false;
      final r = await h.repository().record(goal.id!, fixtureId(70));
      expect(r.comparison, isNull);
      expect(
        h.h.adapter.requests.any((r) => r.path.endsWith('/comparison')),
        false,
      );
    },
  );
  for (final field in [
    'theta_after',
    'sd_before',
    'remaining_gap',
    'evidence_after',
    'status_after',
    'statistical_significance_claimed',
  ]) {
    test('invalid comparison $field rejected', () async {
      final h = await loopHarness(), raw = h.f['comparison'] as Map;
      if (field == 'statistical_significance_claimed') {
        raw[field] = true;
      } else {
        raw['skills'][0][field] = switch (field) {
          'theta_after' => double.nan,
          'sd_before' || 'remaining_gap' => -1.0,
          'evidence_after' => 0,
          _ => 'INSUFFICIENT',
        };
      }
      expect(
        () => ApiReassessmentRepository.parseComparison(raw),
        throwsA(anything),
      );
    });
  }
  test(
    'answered option, milestone assessment and lifecycle use exact contracts',
    () async {
      final h = await loopHarness();
      await h.pin();
      final repo = h.repository();
      Future<void> send(ReassessmentMutation op) async {
        final cp = await repo.checkpoint(loopScope);
        await repo.remember(
          loopScope,
          cp,
          ReassessmentCheckpoint(sessionId: cp.sessionId, pending: op),
        );
        await repo.dispatch(loopScope, op);
      }

      await send(
        ReassessmentMutation(
          ReassessmentAction.pause,
          fixtureId(70),
          fixtureId(81),
        ),
      );
      await send(
        ReassessmentMutation(
          ReassessmentAction.resume,
          fixtureId(70),
          fixtureId(82),
        ),
      );
      await send(
        ReassessmentMutation(
          ReassessmentAction.answer,
          fixtureId(70),
          fixtureId(83),
          itemId: fixtureId(3),
          optionId: 'option-y',
        ),
      );
      expect(h.posts.last.data, {
        'item_id': fixtureId(3),
        'option_id': 'option-y',
      });
      await send(
        ReassessmentMutation(
          ReassessmentAction.complete,
          loopScope.taskId,
          fixtureId(84),
          assessmentId: fixtureId(70),
        ),
      );
      expect(h.posts.last.data, {'assessment_id': fixtureId(70)});
      expect(h.plan['tasks'][2]['reassessment_id'], fixtureId(70));
    },
  );
  test(
    'journal stores identities and replay args only, account/task isolated',
    () async {
      final h = await loopHarness();
      await h.pin();
      final values = h.h.preferences
          .getKeys()
          .where((k) => k.contains('reassessment'))
          .map(h.h.preferences.getString)
          .join();
      for (final forbidden in [
        'posterior',
        'theta',
        'correct_option',
        'SYNTHETIC:',
        'scale_key',
      ]) {
        expect(values, isNot(contains(forbidden)));
      }
      expect(
        (await h.repository(user: 'learner-2').checkpoint(loopScope)).sessionId,
        isNull,
      );
      final other = ReassessmentScope(
        goal.id!,
        fixtureId(10),
        fixtureId(23),
        fixtureId(1),
      );
      expect((await h.repository().checkpoint(other)).sessionId, isNull);
    },
  );
  test(
    'exact comparison ID mismatch rejected without exposing unrelated result',
    () async {
      final h = await loopHarness();
      h.add(state: 'COMPLETED');
      h.f['comparison']['assessment_id'] = fixtureId(99);
      await expectLater(
        h.repository().record(goal.id!, fixtureId(70)),
        throwsFormatException,
      );
    },
  );
}

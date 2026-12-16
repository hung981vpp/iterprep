import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/data/session_ownership.dart';

import 'reassessment_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final status in ['COMPLETED', 'CANCELLED']) {
    test(
      'assessment_terminal reconciles exact $status without claiming successful cancellation',
      () async {
        final h = await loopHarness();
        h.add();
        final session = ApiAssessmentRepository.parse(
              h.sessions[fixtureId(70)],
            ),
            owner = SessionOwnership(h.h.preferences, 'learner-1'),
            key = fixtureId(80);
        await owner.claim(session.id, 'RECOVERY');
        h.onPost = (_) {
          h.sessions[session.id]!['status'] = status;
          h.currentId = null;
          return h.failure('assessment_terminal');
        };
        await owner.cancelUnbound(h.h.api, session, key);
        final saved = jsonDecode(
          h.h.preferences.getString('${owner.key(session.id)}.cancel')!,
        ) as Map;
        expect(saved['key'], key);
        expect(saved['attempts'], 1);
        expect(saved['ack'], isNot(true));
        expect(saved['resolved'], true);
        expect(saved['outcome'], 'TERMINAL_RECONCILED');
        expect(saved['terminal_status'], status);
        expect(await owner.owner(session.id), 'RECOVERY');
        expect(await owner.pendingSession(), isNull);
        expect((await owner.recovery(session.id)).pending, isNull);
        final gets = h.h.adapter.requests.where(
          (r) => r.method == 'GET' && r.path == 'assessments/${session.id}',
        );
        expect(gets.length, 1);
        expect(
          gets.single.headers['Authorization'],
          'Bearer test-access-token',
        );
        final legacy = ApiAssessmentRepository(
          h.h.api,
          owners: SessionOwnership(h.h.preferences, 'learner-1'),
        );
        expect(await legacy.current(), isNull);
        h.add(mode: 'INITIAL', id: 71);
        expect((await legacy.current())!.id, fixtureId(71));
        final before = h.posts.length;
        await owner.cancelUnbound(h.h.api, session, key);
        expect(h.posts.length, before);
        expect(
          jsonDecode(
            h.h.preferences.getString('${owner.key(session.id)}.cancel')!,
          ),
          saved,
        );
      },
    );
  }
  for (final kind in [
    'offline',
    'missing',
    'wrong-id',
    'wrong-goal',
    'active',
    'baseline',
    'missing-history',
  ]) {
    test(
      'failed $kind reconciliation preserves pending and allows same-key recovery',
      () async {
        final h = await loopHarness();
        h.add();
        final session = ApiAssessmentRepository.parse(
              h.sessions[fixtureId(70)],
            ),
            owner = SessionOwnership(h.h.preferences, 'learner-1'),
            key = fixtureId(80);
        h.onPost = (_) {
          h.sessions[session.id]!['status'] = kind == 'active'
              ? 'ACTIVE'
              : 'COMPLETED';
          if (kind == 'baseline') {
            h.entries.single['baseline_id'] = fixtureId(99);
          }
          if (kind == 'missing-history') h.historyVisible = false;
          return h.failure('assessment_terminal');
        };
        h.onGet = (r) {
          if (r.path != 'assessments/${session.id}') return null;
          if (kind == 'offline') {
            return h.failure('assessment_unavailable', status: 503);
          }
          if (kind == 'missing') {
            return h.failure('assessment_not_found', status: 404);
          }
          if (kind == 'wrong-id') {
            return jsonResponse({
              ...h.sessions[session.id]!,
              'id': fixtureId(99),
            });
          }
          if (kind == 'wrong-goal') {
            return jsonResponse({
              ...h.sessions[session.id]!,
              'goal_id': fixtureId(99),
            });
          }
          return null;
        };
        await expectLater(
          owner.cancelUnbound(h.h.api, session, key),
          throwsA(anything),
        );
        expect(await owner.pendingSession(), session.id);
        expect((await owner.recovery(session.id)).pending, key);
        final saved = jsonDecode(
          h.h.preferences.getString('${owner.key(session.id)}.cancel')!,
        ) as Map;
        expect(saved['attempts'], 1);
        expect(saved['ack'], isNot(true));
        expect(saved['resolved'], isNot(true));
        expect(await owner.owner(session.id), 'RECOVERY');
        h.onGet = null;
        h.historyVisible = true;
        h.entries.single['baseline_id'] = loopScope.baselineId;
        h.onPost = (_) {
          h.sessions[session.id]!['status'] = 'COMPLETED';
          h.currentId = null;
          return h.failure('assessment_terminal');
        };
        await SessionOwnership(
          h.h.preferences,
          'learner-1',
        ).cancelUnbound(h.h.api, session, key);
        expect(await owner.pendingSession(), isNull);
        expect((await owner.recovery(session.id)).attempts, 2);
        expect(h.posts.every((r) => r.headers['Idempotency-Key'] == key), true);
      },
    );
  }
  test(
    'uncertain transport must not reconcile from a terminal-looking snapshot',
    () async {
      final h = await loopHarness();
      h.add();
      final session = ApiAssessmentRepository.parse(h.sessions[fixtureId(70)]),
          owner = SessionOwnership(h.h.preferences, 'learner-1');
      h.onPost = (_) {
        h.sessions[session.id]!['status'] = 'COMPLETED';
        throw const ApiFailure('Synthetic timeout');
      };
      await expectLater(
        owner.cancelUnbound(h.h.api, session, fixtureId(80)),
        throwsA(isA<ApiFailure>()),
      );
      expect(await owner.pendingSession(), session.id);
      expect(
        h.h.adapter.requests.any(
          (r) => r.path == 'assessments/${session.id}' && r.method == 'GET',
        ),
        false,
      );
    },
  );
  test('lost successful cancellation ACK replays receipt and remains a cancellation outcome', () async {
    final h = await loopHarness();
    h.add();
    final session = ApiAssessmentRepository.parse(h.sessions[fixtureId(70)]),
        owner = SessionOwnership(h.h.preferences, 'learner-1'),
        key = fixtureId(80);
    h.onPost = (r) {
      h.post(r);
      throw const ApiFailure('Synthetic lost ACK');
    };
    await expectLater(
      owner.cancelUnbound(h.h.api, session, key),
      throwsA(anything),
    );
    expect(await owner.pendingSession(), session.id);
    h.onPost = null;
    await SessionOwnership(
      h.h.preferences,
      'learner-1',
    ).cancelUnbound(h.h.api, session, key);
    final saved = jsonDecode(
      h.h.preferences.getString('${owner.key(session.id)}.cancel')!,
    ) as Map;
    expect(saved['ack'], true);
    expect(saved['outcome'], 'CANCELLED');
    expect(saved['resolved'], isNot(true));
    expect(saved['attempts'], 2);
    expect(saved['key'], key);
    expect(await owner.pendingSession(), isNull);
    expect(h.posts.length, 2);
  });
}

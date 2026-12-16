import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/data/session_ownership.dart';
import 'package:iterprep/features/assessment/domain/reassessment.dart';

import 'reassessment_test_support.dart';
import 'reassessment_screen_test.dart' show mountLoop, tapLoop;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final action in [
    'answer',
    'pause',
    'resume',
    'cancel',
    'next',
    'finish',
  ]) {
    test('legacy $action rejects verified REASSESS with zero POST', () async {
      final h = await loopHarness();
      h.add();
      final legacy = ApiAssessmentRepository(h.h.api);
      await expectLater(
        action == 'answer'
            ? legacy.answer(
                fixtureId(70),
                fixtureId(3),
                'option-y',
                fixtureId(80),
              )
            : legacy.transition(fixtureId(70), action, fixtureId(80)),
        throwsA(isA<ApiFailure>()),
      );
      expect(h.posts, isEmpty);
    });
  }
  test(
    'missing identity blocks legacy cancellation without guessing INITIAL',
    () async {
      final h = await loopHarness();
      h.add();
      h.historyVisible = false;
      await expectLater(
        ApiAssessmentRepository(h.h.api)
            .transition(fixtureId(70), 'cancel', fixtureId(80)),
        throwsA(anything),
      );
      expect(h.posts, isEmpty);
    },
  );
  test('INITIAL lifecycle still uses verified INITIAL identity', () async {
    final h = await loopHarness();
    h.add(mode: 'INITIAL');
    await ApiAssessmentRepository(h.h.api)
        .transition(fixtureId(70), 'cancel', fixtureId(80));
    expect(h.posts.single.path, 'assessments/${fixtureId(70)}/cancel');
  });
  testWidgets(
    'Assessment and History use the same in-flight scoped answer journal',
    (t) async {
      final h = await loopHarness();
      await h.pin();
      final sent = Completer<void>(), ack = Completer<void>();
      addTearDown(() {
        if (!ack.isCompleted) ack.complete();
      });
      h.onPost = (r) {
        sent.complete();
        return ack.future.then((_) => h.post(r));
      };
      final m = await mountLoop(t, h, realAssessment: true);
      await tapLoop(t, 'Phương án thứ hai');
      await t.ensureVisible(find.text('Gửi câu trả lời'));
      await t.tap(find.text('Gửi câu trả lời'));
      for (var i = 0; i < 50 && !sent.isCompleted; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(sent.isCompleted, true);
      m.router.go('/assessment');
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      final pending = await h.repository().checkpoint(loopScope);
      expect(pending.pending, isNotNull);
      final retry = h.repository().dispatch(loopScope, pending.pending!);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(h.posts.length, 1);
      m.router.go('/history');
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(h.posts.length, 1);
      m.router.go('/assessment');
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      ack.complete();
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      await retry;
      expect(h.answers, 1);
      expect((await h.repository().checkpoint(loopScope)).pending, isNull);
    },
  );
  testWidgets(
    'uncertain answer keeps key and attempts when switching all three routes',
    (t) async {
      final h = await loopHarness();
      await h.pin();
      h.onPost = (_) => h.failure('assessment_unavailable', status: 503);
      final m = await mountLoop(t, h, realAssessment: true);
      await tapLoop(t, 'Phương án thứ nhất');
      await tapLoop(t, 'Gửi câu trả lời');
      final first = h.posts.single;
      for (final route in ['/assessment', '/history', '/assessment']) {
        m.router.go(route);
        await t.pumpAndSettle();
        if (route == '/assessment') {
          await tapLoop(t, 'Thử lại yêu cầu đánh giá');
        }
      }
      expect(h.posts.length, 3);
      expect(
        h.posts.every(
          (r) =>
              r.headers['Idempotency-Key'] ==
                  first.headers['Idempotency-Key'] &&
              r.data.toString() == first.data.toString(),
        ),
        true,
      );
      m.router.go(
        '/reassessment/${loopScope.planId}/${loopScope.taskId}?goal=${goal.id}&baseline=${loopScope.baselineId}',
      );
      await t.pumpAndSettle();
      expect(find.text('Đã đạt giới hạn 3 lần gửi'), findsOneWidget);
      expect((await h.repository().checkpoint(loopScope)).attempts, 3);
    },
  );
  testWidgets(
    'stale plan recovery replays original uncertain answer before allowing cancellation',
    (t) async {
      final h = await loopHarness();
      await h.pin();
      h.onPost = (_) => h.failure('assessment_unavailable', status: 503);
      final m = await mountLoop(t, h, realAssessment: true);
      await tapLoop(t, 'Phương án thứ nhất');
      await tapLoop(t, 'Gửi câu trả lời');
      final first = h.posts.single;
      h.plan['usable'] = false;
      m.router.go('/assessment');
      await t.pumpAndSettle();
      await tapLoop(t, 'Hủy phiên đã xác minh');
      await tapLoop(t, 'Xác nhận hủy');
      expect(h.posts.length, 1);
      h.onPost = null;
      await tapLoop(t, 'Xác minh yêu cầu đang chờ');
      expect(
        h.posts.last.headers['Idempotency-Key'],
        first.headers['Idempotency-Key'],
      );
      expect(h.answers, 1);
    },
  );
  testWidgets('foreign goal scoped recovery preserves valid cancellation', (
    t,
  ) async {
    final h = await loopHarness();
    await h.pin();
    h.plan['usable'] = false;
    final m = await mountLoop(t, h, realAssessment: true, route: '/assessment');
    await m.c
        .read(goalProvider.notifier)
        .save(
          CareerGoal(
            id: fixtureId(99),
            frameworkId: goal.frameworkId,
            version: 1,
            role: 'Other',
            level: 'Fresher',
            technology: 'Python',
            isCurrent: true,
          ),
        );
    await t.pumpAndSettle();
    await tapLoop(t, 'Hủy phiên đã xác minh');
    await tapLoop(t, 'Xác nhận hủy');
    expect(h.posts.single.path, 'assessments/${fixtureId(70)}/cancel');
    expect(h.sessions[fixtureId(70)]!['status'], 'CANCELLED');
    expect(h.starts, 0);
  });
  test('unbound cancellation lost ACK restores terminal session and exact key after recreation', () async {
    final h = await loopHarness();
    h.add();
    final owners = SessionOwnership(h.h.preferences, 'learner-1'),
        s = ApiAssessmentRepository.parse(h.sessions[fixtureId(70)]);
    await owners.claim(s.id, 'RECOVERY');
    h.onPost = (r) {
      h.post(r);
      throw const ApiFailure('Synthetic lost ACK');
    };
    await expectLater(
      owners.cancelUnbound(h.h.api, s, fixtureId(80)),
      throwsA(anything),
    );
    final legacy = ApiAssessmentRepository(
      h.h.api,
      owners: SessionOwnership(h.h.preferences, 'learner-1'),
    );
    expect((await legacy.current())!.id, s.id);
    h.onPost = null;
    await owners.cancelUnbound(h.h.api, s, fixtureId(80));
    expect(h.posts.length, 2);
    expect(
      h.posts.every((r) => r.headers['Idempotency-Key'] == fixtureId(80)),
      true,
    );
    expect(await owners.pendingSession(), isNull);
  });
  test('recovery owner fences independent scoped mutation without touching pending journal', () async {
    final h = await loopHarness();
    await h.pin();
    await SessionOwnership(
      h.h.preferences,
      'learner-1',
    ).claim(fixtureId(70), 'RECOVERY');
    final r = h.repository(),
        old = await r.checkpoint(loopScope),
        op = ReassessmentMutation(
          ReassessmentAction.cancel,
          fixtureId(70),
          fixtureId(80),
        );
    await r.remember(
      loopScope,
      old,
      ReassessmentCheckpoint(sessionId: fixtureId(70), pending: op),
    );
    await expectLater(r.dispatch(loopScope, op), throwsA(isA<ApiFailure>()));
    expect(h.posts, isEmpty);
    expect((await r.checkpoint(loopScope)).pending!.sameAs(op), true);
  });
  test('unbound recovery preserves cumulative three-attempt limit and account isolation', () async {
    final h = await loopHarness();
    h.add();
    final s = ApiAssessmentRepository.parse(h.sessions[fixtureId(70)]);
    h.onPost = (_) => h.failure('assessment_unavailable', status: 503);
    for (var i = 0; i < 3; i++) {
      await expectLater(
        SessionOwnership(
          h.h.preferences,
          'learner-1',
        ).cancelUnbound(h.h.api, s, fixtureId(80)),
        throwsA(isA<ApiFailure>()),
      );
    }
    await SessionOwnership(
      h.h.preferences,
      'learner-1',
    ).cancelUnbound(h.h.api, s, fixtureId(80));
    expect(h.posts.length, 3);
    expect(
      (await SessionOwnership(h.h.preferences, 'learner-1').recovery(s.id))
          .attempts,
      3,
    );
    expect(
      await SessionOwnership(h.h.preferences, 'learner-2').owner(s.id),
      isNull,
    );
    await expectLater(
      SessionOwnership(
        h.h.preferences,
        'learner-1',
      ).cancelUnbound(h.h.api, s, fixtureId(81)),
      throwsStateError,
    );
    expect(h.posts.length, 3);
  });
  testWidgets(
    'historical reassessment recovery stays read-only without pending mutation',
    (t) async {
      final h = await loopHarness();
      h.add(state: 'COMPLETED');
      h.plan['usable'] = false;
      await mountLoop(t, h, route: '/history', realAssessment: true);
      await tapLoop(t, 'Xem kết quả lịch sử');
      await tapLoop(t, 'Phục hồi phiên đánh giá lại');
      await tapLoop(t, 'Hủy phiên đã xác minh');
      expect(h.posts, isEmpty);
    },
  );
  testWidgets(
    'recovery cancellation confirmation invalidates on account change',
    (t) async {
      final h = await loopHarness();
      await h.pin();
      h.plan['usable'] = false;
      await mountLoop(t, h, route: '/assessment', realAssessment: true);
      await tapLoop(t, 'Hủy phiên đã xác minh');
      await h.h.auth.signOut();
      await t.pumpAndSettle();
      await tapLoop(t, 'Xác nhận hủy');
      expect(h.posts, isEmpty);
    },
  );
}

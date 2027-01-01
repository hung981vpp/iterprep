import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/features/assessment/assessment.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/domain/assessment_session.dart';
import 'package:iterprep/features/assessment/presentation/session_controller.dart';
import 'package:iterprep/features/career/career.dart';

import 'assessment_test.dart' as fixture;

class RefreshRepository extends fixture.FixtureRepository {
  Completer<AssessmentReadiness>? readinessWait;
  Completer<AssessmentSession?>? currentWait;

  @override
  Future<AssessmentReadiness> readiness(CareerGoal goal) async {
    if (readinessWait == null) return super.readiness(goal);
    readinessReads++;
    return readinessWait!.future;
  }

  @override
  Future<AssessmentSession?> current() async {
    if (currentWait == null) return super.current();
    currentReads++;
    return currentWait!.future;
  }
}

Future<void> pullToRefresh(WidgetTester t) async {
  final scroll = find.byType(CustomScrollView).first;
  final pull = await t.startGesture(
    t.getTopLeft(scroll) + const Offset(80, 140),
  );
  await pull.moveBy(const Offset(0, 80));
  await t.pump();
  await pull.moveBy(const Offset(0, 280));
  await t.pump();
  await pull.up();
  await t.pump(const Duration(milliseconds: 400));
}

Finder refreshSpinner() => find.descendant(
  of: find.byType(CupertinoSliverRefreshControl),
  matching: find.byType(CupertinoActivityIndicator),
);

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'pull reloads both reads and waits for the slower one, dark=$dark',
      (t) async {
        final repo = RefreshRepository()..readinessCode = 'exploratory_ready';
        await fixture.mount(t, repo, dark: dark);
        final reads = repo.currentReads;
        final checks = repo.readinessReads;
        repo.currentWait = Completer<AssessmentSession?>();
        repo.readinessWait = Completer<AssessmentReadiness>();
        await pullToRefresh(t);
        expect(repo.currentReads, reads + 1);
        expect(repo.readinessReads, checks + 1);
        expect(refreshSpinner(), findsOneWidget);
        // A second request during refresh must not start more network reads.
        await t
            .widget<CupertinoSliverRefreshControl>(
              find.byType(CupertinoSliverRefreshControl),
            )
            .onRefresh!();
        expect(repo.currentReads, reads + 1);
        expect(repo.readinessReads, checks + 1);
        repo.currentWait!.complete(null);
        await t.pump(const Duration(milliseconds: 200));
        expect(refreshSpinner(), findsOneWidget);
        repo.readinessWait!.complete(
          const AssessmentReadiness(
            ready: true,
            reason: 'SYNTHETIC ready',
            code: 'exploratory_ready',
          ),
        );
        await t.pumpAndSettle();
        expect(refreshSpinner(), findsNothing);
        expect(find.text('Bắt đầu đánh giá'), findsOneWidget);
        expect(repo.starts, 0);
        expect(repo.answers, 0);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('refresh failure finishes the gesture and the header can retry', (
    t,
  ) async {
    final repo = RefreshRepository();
    await fixture.mount(t, repo);
    repo.currentWait = Completer<AssessmentSession?>();
    repo.readinessWait = Completer<AssessmentReadiness>();
    await pullToRefresh(t);
    repo.currentWait!.completeError(StateError('SYNTHETIC unavailable'));
    repo.readinessWait!.completeError(StateError('SYNTHETIC unavailable'));
    await t.pumpAndSettle();
    expect(refreshSpinner(), findsNothing);
    expect(
      find.text('Chưa kiểm tra được điều kiện đánh giá. Vui lòng tải lại.'),
      findsOneWidget,
    );
    expect(repo.starts, 0);
    repo.currentWait = null;
    repo.readinessWait = null;
    await fixture.tap(t, 'Tải lại trạng thái');
    expect(find.text('Bắt đầu đánh giá'), findsOneWidget);
    expect(repo.starts, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'pull during answer submission does not reload or repeat the answer',
    (t) async {
      final repo = RefreshRepository()
        ..value = ApiAssessmentRepository.parse(fixture.contract()['active'])
        ..wait = Completer<AssessmentSession>();
      final container = await fixture.mount(t, repo);
      final reads = repo.currentReads;
      final checks = repo.readinessReads;
      final answer = container
          .read(assessmentSessionProvider.notifier)
          .answer('option-x');
      await t.pump();
      await pullToRefresh(t);
      expect(repo.currentReads, reads);
      expect(repo.readinessReads, checks);
      expect(repo.answers, 1);
      repo.wait!.complete(
        ApiAssessmentRepository.parse(
          fixture.contract()['completed_unpublished'],
        ),
      );
      await answer;
      await t.pumpAndSettle();
      expect(repo.answers, 1);
      expect(t.takeException(), isNull);
    },
  );
}

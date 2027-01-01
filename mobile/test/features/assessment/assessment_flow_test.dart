import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/features/assessment/assessment.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/domain/assessment_session.dart';
import 'package:iterprep/features/assessment/presentation/assessment_screen.dart';
import 'package:iterprep/features/career/career.dart';

import '../../support/fake_onboarding_repository.dart';
import 'assessment_test.dart' as fixture;

AssessmentSession completed({bool exploratory = true, bool oldGoal = false}) {
  final raw = Map<String, dynamic>.from(
    fixture.contract()['completed_unpublished'] as Map,
  );
  raw['measurement_mode'] = exploratory ? 'EXPLORATORY' : 'CALIBRATED';
  raw['answered_count'] = 2;
  raw['result_available'] = !exploratory;
  if (oldGoal) raw['goal_id'] = '00000000-0000-4000-8000-000000000099';
  raw['exploratory_summary'] = [
    {'skill_id': 'python', 'answered': 2, 'correct': 1},
  ];
  raw['results'] = [
    {
      'skill_id': 'python',
      'evidence_count': 2,
      'status': 'BELOW',
      'theta_hat': -0.3,
      'posterior_sd': 0.4,
    },
  ];
  return ApiAssessmentRepository.parse(raw);
}

Future<GoRouter> mountRouter(
  WidgetTester t,
  fixture.FixtureRepository repo,
) async {
  final router = GoRouter(
    initialLocation: '/assessment',
    routes: [
      GoRoute(path: '/assessment', builder: (_, _) => const AssessmentScreen()),
      GoRoute(path: '/learning', builder: (_, _) => const Text('Ôn tập')),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        careerRepositoryProvider.overrideWithValue(
          FakeOnboardingRepository()..current = fixture.goal,
        ),
        assessmentRepositoryProvider.overrideWithValue(repo),
      ],
      child: CupertinoApp.router(routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('app bar and actions stay available while reading results', (
    t,
  ) async {
    await fixture.mount(t, fixture.FixtureRepository()..value = completed());
    final history = find.bySemanticsLabel('Lịch sử đánh giá');
    final refresh = find.bySemanticsLabel('Tải lại trạng thái');
    final top = t.getCenter(history).dy;
    expect(find.text('Đánh giá'), findsOneWidget);
    expect(t.getSize(history).height, greaterThanOrEqualTo(48));
    expect(t.getSize(refresh).height, greaterThanOrEqualTo(48));
    await t.ensureVisible(find.text('Xem bước ôn tập'));
    await t.pumpAndSettle();
    expect(t.getCenter(history).dy, top);
    expect(t.getCenter(refresh).dy, top);
    expect(t.takeException(), isNull);
  });

  for (final exploratory in [true, false]) {
    testWidgets('learning link preserves scope, exploratory=$exploratory', (
      t,
    ) async {
      final session = completed(exploratory: exploratory);
      final repo = fixture.FixtureRepository()..value = session;
      final router = await mountRouter(t, repo);
      expect(repo.starts, 0);
      await fixture.tap(t, 'Xem bước ôn tập');
      expect(find.text('Ôn tập'), findsOneWidget);
      final uri = router.state.uri;
      expect(uri.path, '/learning');
      expect(uri.queryParameters['goal'], session.goalId);
      expect(
        uri.queryParameters['assessment'],
        exploratory ? isNull : session.id,
      );
      expect(repo.answers, 0);
      expect(repo.starts, 0);
    });
  }

  testWidgets('old goal and cancelled sessions offer no learning handoff', (
    t,
  ) async {
    await fixture.mount(
      t,
      fixture.FixtureRepository()..value = completed(oldGoal: true),
    );
    expect(find.text('Xem bước ôn tập'), findsNothing);
    final raw = Map<String, dynamic>.from(fixture.contract()['active'] as Map)
      ..['status'] = 'CANCELLED'
      ..['current_item'] = null;
    await fixture.mount(
      t,
      fixture.FixtureRepository()..value = ApiAssessmentRepository.parse(raw),
    );
    expect(find.text('Xem bước ôn tập'), findsNothing);
    expect(find.text('Xem hồ sơ năng lực'), findsNothing);
  });

  for (final dark in [false, true]) {
    for (final size in [const Size(375, 812), const Size(844, 390)]) {
      testWidgets('intro and results remain readable: $dark $size at 2x', (
        t,
      ) async {
        final repo = fixture.FixtureRepository()
          ..readinessCode = 'exploratory_ready';
        await fixture.mount(
          t,
          repo,
          dark: dark,
          size: size,
          textScale: 2,
          reduceMotion: true,
        );
        expect(find.text('Đánh giá thăm dò'), findsOneWidget);
        expect(repo.starts, 0);
        await t.ensureVisible(find.text('Bắt đầu đánh giá'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await fixture.mount(
          t,
          fixture.FixtureRepository()..value = completed(),
          dark: dark,
          size: size,
          textScale: 2,
          reduceMotion: true,
        );
        await t.ensureVisible(find.text('Xem bước ôn tập'));
        await t.pumpAndSettle();
        expect(find.text('Đạt mục tiêu'), findsNothing);
        expect(find.textContaining('Ước lượng năng lực:'), findsNothing);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('capture intro and result with synthetic fixture data only', (
    t,
  ) async {
    await (FontLoader(
      'GoogleSans',
    )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
    final output = Directory('../output/research/assessment-flow');
    await t.runAsync(() => output.create(recursive: true));
    for (final dark in [false, true]) {
      for (final result in [false, true]) {
        await fixture.mount(
          t,
          fixture.FixtureRepository()
            ..readinessCode = 'exploratory_ready'
            ..value = result ? completed() : null,
          dark: dark,
        );
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('assessment-capture')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/synthetic-${result ? 'result' : 'intro'}-${dark ? 'dark' : 'light'}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      }
    }
  });
}

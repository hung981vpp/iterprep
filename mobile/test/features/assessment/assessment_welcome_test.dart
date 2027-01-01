import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/app/shell.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/assessment/assessment.dart';
import 'package:iterprep/features/assessment/domain/assessment_session.dart';
import 'package:iterprep/features/assessment/presentation/session_controller.dart';
import 'package:iterprep/features/assessment/presentation/assessment_screen.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/shared/widgets/app_page.dart';

import '../../support/fake_onboarding_repository.dart';
import 'assessment_test.dart' as fixture;
import 'assessment_refresh_test.dart' show RefreshRepository;

void main() {
  setUpAll(() async {
    await (FontLoader(
      'GoogleSans',
    )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  testWidgets(
    'details explain submission and pause without starting a session',
    (t) async {
      final repo = RefreshRepository()..readinessCode = 'exploratory_ready';
      await fixture.mount(t, repo);
      const pause =
          'Bài làm được lưu khi tạm dừng; thời hạn của phiên vẫn giữ nguyên.';
      expect(find.text(pause), findsNothing);
      await fixture.tap(t, 'Về bài đánh giá');
      expect(find.text(pause), findsOneWidget);
      expect(
        find.text('Chọn phương án rồi nhấn gửi để xác nhận câu trả lời.'),
        findsOneWidget,
      );
      expect(repo.starts, 0);
      expect(repo.answers, 0);
      await fixture.tap(t, 'Về bài đánh giá');
      expect(find.text(pause), findsNothing);
      await fixture.tap(t, 'Bắt đầu đánh giá');
      expect(repo.starts, 1);
      expect(find.text('Gửi câu trả lời'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('start is visible above real tabs on a small phone, dark=$dark', (
      t,
    ) async {
      t.view.physicalSize = const Size(375, 812);
      t.view.devicePixelRatio = 1;
      t.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPadding);
      final repo = RefreshRepository()..readinessCode = 'exploratory_ready';
      final router = GoRouter(
        initialLocation: '/assessment',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => AppShell(shell: shell),
            branches: [
              for (final path in [
                '/home',
                '/assessment',
                '/learning',
                '/ai',
                '/profile',
              ])
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: path,
                      builder: (_, _) => path == '/assessment'
                          ? const AssessmentScreen()
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
            ],
          ),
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
          child: CupertinoApp.router(
            debugShowCheckedModeBanner: false,
            routerConfig: router,
            theme: appTheme(dark ? Brightness.dark : Brightness.light),
            builder: (_, child) => RepaintBoundary(
              key: const ValueKey('welcome-shell'),
              child: child!,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final start = find.widgetWithText(CupertinoButton, 'Bắt đầu đánh giá');
      final tabs = find.byKey(const ValueKey('main-flat-tabs'));
      final button = t.getRect(start);
      expect(button.bottom, lessThan(t.getTopLeft(tabs).dy));
      expect(button.height, greaterThanOrEqualTo(48));
      expect(t.widget<CupertinoButton>(start).onPressed, isNotNull);
      expect(repo.starts, 0);
      expect(t.takeException(), isNull);
      repo.currentWait = Completer<AssessmentSession?>();
      final container = ProviderScope.containerOf(
        t.element(find.byType(AssessmentScreen)),
      );
      final reload = container
          .read(assessmentSessionProvider.notifier)
          .refresh();
      await t.pump(const Duration(milliseconds: 100));
      final indicator = find.byKey(const ValueKey('page-loading-indicator'));
      final viewport = t.getRect(find.byType(CustomScrollView));
      expect(t.getCenter(indicator), viewport.center);
      expect(viewport.bottom, t.getTopLeft(tabs).dy);
      expect(find.text('Bắt đầu đánh giá'), findsNothing);
      expect(t.widget<AppPage>(find.byType(AppPage)).onRefresh, isNotNull);
      expect(t.takeException(), isNull);
      if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] == '1') {
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('welcome-shell')),
        );
        await t.runAsync(() async {
          final out = Directory('../output/research/assessment-welcome');
          await out.create(recursive: true);
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${out.path}/synthetic-centered-loading-${dark ? 'dark' : 'light'}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      repo.currentWait!.complete(null);
      await reload;
      await t.pumpAndSettle();
    });
  }
}

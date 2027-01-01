import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/career/domain/career_framework.dart';
import 'package:iterprep/features/career/presentation/onboarding_controller.dart';
import 'package:iterprep/features/career/presentation/onboarding_screen.dart';

import '../../../support/fake_auth_repository.dart';
import '../../../support/fake_onboarding_repository.dart';

Future<ProviderContainer> mount(
  WidgetTester tester,
  FakeOnboardingRepository career, {
  bool dark = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'dark': dark,
    'goal.v1': 'legacy-value',
  });
  final auth = FakeAuthRepository()..signedIn();
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(
        await SharedPreferences.getInstance(),
      ),
      authRepositoryProvider.overrideWithValue(auth),
      careerRepositoryProvider.overrideWithValue(career),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await auth.dispose();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const IterPrepApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> tapChoice(WidgetTester tester, String text) async {
  final label = find.text(text);
  if (label.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      label,
      160,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(label);
  await tester.pumpAndSettle();
  await tester.tap(label);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Reopening onboarding reloads newly published technology choices',
    (tester) async {
      final career = FakeOnboardingRepository()
        ..catalog = CareerCatalog.published([]);
      final container = await mount(tester, career);
      await tapChoice(tester, 'Backend Developer');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'Intern');
      await tapChoice(tester, 'Tiếp tục');
      expect(
        find.textContaining('Chưa có khung năng lực được công bố'),
        findsOneWidget,
      );
      container.read(routerProvider).go('/home');
      await tester.pumpAndSettle();
      career.catalog = CareerCatalog.published(const [
        CareerFramework(
          id: 'published-python',
          careerRoleId: 'backend-role',
          role: 'Backend Developer',
          level: 'Intern',
          technology: 'Python',
          version: 1,
          skills: ['HTTP'],
        ),
      ]);
      container.read(routerProvider).go('/onboarding');
      await tester.pumpAndSettle();
      await tapChoice(tester, 'Backend Developer');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'Intern');
      await tapChoice(tester, 'Tiếp tục');
      expect(find.text('Python'), findsOneWidget);
      expect(
        find.textContaining('Chưa có khung năng lực được công bố'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Reopening onboarding reloads current role names from the API', (
    tester,
  ) async {
    final career = FakeOnboardingRepository();
    final container = await mount(tester, career);
    expect(career.roleReads, 1);
    container.read(routerProvider).go('/home');
    await tester.pumpAndSettle();
    career.roleOptions = const [
      CareerRole(
        id: 'new-role',
        code: 'new-specialty',
        name: 'Vị trí mới từ DB',
      ),
    ];
    container.read(routerProvider).go('/onboarding');
    await tester.pumpAndSettle();
    expect(career.roleReads, 2);
    expect(find.text('Vị trí mới từ DB'), findsOneWidget);
    expect(find.text('Frontend Developer'), findsNothing);
  });

  testWidgets(
    'Role API failure has no fixed fallback; retry loads new roles and saves by ID',
    (tester) async {
      final career = FakeOnboardingRepository()..failRoles = true;
      career.roleOptions = const [
        CareerRole(
          id: 'data-role',
          code: 'data_engineer',
          name: 'Data Engineer',
        ),
      ];
      career.catalog = CareerCatalog.published(const [
        CareerFramework(
          id: 'data-v1',
          careerRoleId: 'data-role',
          role: 'Data Engineering',
          level: 'Intern',
          technology: 'Python',
          version: 1,
          skills: ['SQL'],
        ),
      ]);
      await mount(tester, career);
      final next = find.byKey(const ValueKey('onboarding-continue'));
      expect(
        find.text('Chưa tải được danh sách vị trí. Bạn thử lại nhé.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('onboarding-error-illustration')),
        findsOneWidget,
      );
      expect(find.text('Chưa tải được danh mục'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('onboarding-catalog-empty')),
        findsNothing,
      );
      expect(find.text('Frontend Developer'), findsNothing);
      expect(tester.widget<GlassButton>(next).enabled, isFalse);
      career.failRoles = false;
      career.pendingRoles = Completer<void>();
      await tester.tap(find.text('Tải lại'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('career-roles-loading')),
        findsOneWidget,
      );
      expect(tester.widget<GlassButton>(next).enabled, isFalse);
      career.pendingRoles!.complete();
      await tester.pumpAndSettle();
      expect(career.roleReads, 2);
      await tapChoice(tester, 'Data Engineer');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'Intern');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'Python');
      await tapChoice(tester, 'Hoàn tất');
      expect(career.current?.frameworkId, 'data-v1');
      expect(career.saves, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('Catalog load error illustration stays usable dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = dark ? 2 : 1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final career = FakeOnboardingRepository()..failRoles = true;
      final container = await mount(tester, career, dark: dark);
      final art = find.byKey(const ValueKey('onboarding-error-illustration'));
      expect(art, findsOneWidget);
      expect(tester.getCenter(art).dx, closeTo(375 / 2, .01));
      final message = find.text(
        'Chưa tải được danh sách vị trí. Bạn thử lại nhé.',
      );
      expect(tester.widget<Text>(message).textAlign, TextAlign.center);
      expect(find.textContaining('Chưa có khung năng lực'), findsNothing);
      expect(tester.takeException(), isNull);
      career.failRoles = false;
      await tapChoice(tester, 'Tải lại');
      expect(art, findsNothing);
      expect(find.text('Frontend Developer'), findsOneWidget);
      await tapChoice(tester, 'Backend Developer');
      expect(container.read(onboardingProvider).role?.id, 'backend-role');
      expect(career.saves, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Technology load error retries without losing role and level', (
    tester,
  ) async {
    final career = _FailingCatalogRepository();
    final container = await mount(tester, career);
    await tapChoice(tester, 'Backend Developer');
    await tapChoice(tester, 'Tiếp tục');
    await tapChoice(tester, 'Intern');
    await tapChoice(tester, 'Tiếp tục');
    expect(
      find.text('Chưa tải được công nghệ phù hợp. Bạn thử lại nhé.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('onboarding-error-illustration')),
      findsOneWidget,
    );
    expect(find.textContaining('Chưa có khung năng lực'), findsNothing);
    expect(
      tester
          .widget<GlassButton>(
            find.byKey(const ValueKey('onboarding-continue')),
          )
          .enabled,
      isFalse,
    );
    career.failCatalog = false;
    await tapChoice(tester, 'Tải lại');
    expect(find.text('Python'), findsOneWidget);
    expect(container.read(onboardingProvider).role?.id, 'backend-role');
    expect(container.read(onboardingProvider).level, 'Intern');
    expect(career.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Empty active-role catalog cannot advance or invent choices', (
    tester,
  ) async {
    final career = FakeOnboardingRepository()..roleOptions = [];
    await mount(tester, career);
    expect(find.text('Chưa có vị trí đang hoạt động.'), findsOneWidget);
    expect(find.text('Frontend Developer'), findsNothing);
    expect(find.text('Backend Developer'), findsNothing);
    expect(
      tester
          .widget<GlassButton>(
            find.byKey(const ValueKey('onboarding-continue')),
          )
          .enabled,
      isFalse,
    );
    expect(career.saves, 0);
  });

  testWidgets(
    'Options slide, only text fades down then up; artwork and three tracks stay fixed',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, FakeOnboardingRepository());
      await tapChoice(tester, 'Frontend Developer');
      final next = find.byKey(const ValueKey('onboarding-continue'));
      final previous = find.byKey(const ValueKey('onboarding-previous'));
      final roleTitle = find.text('Bạn muốn hướng đến\nvị trí nào?');
      final levelTitle = find.text('Bạn đang ở\nchặng đường nào?');
      expect(find.text('Mục tiêu học tập'), findsNothing);
      expect(find.text('1/3'), findsNothing);
      expect(find.byKey(const ValueKey('onboarding-progress')), findsOneWidget);
      final footerPosition = tester.getTopLeft(next);
      final rolePosition = tester.getTopLeft(find.text('Frontend Developer'));
      final roleHeadingPosition = tester.getTopLeft(roleTitle);
      final illustration = find.byKey(
        const ValueKey('onboarding-interview-illustration'),
      );
      final illustrationBounds = tester.getRect(illustration);
      final progress = find.byKey(const ValueKey('onboarding-progress'));
      final progressBounds = tester.getRect(progress);
      final nextFill = find.byKey(const ValueKey('onboarding-progress-fill-1'));
      final segmentWidth = tester
          .getSize(find.byKey(const ValueKey('onboarding-progress-fill-0')))
          .width;
      expect(tester.getSize(nextFill).width, 0);
      expect(
        find.byKey(const ValueKey('onboarding-progress-fill-2')),
        findsOneWidget,
      );

      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final incomingLevelPosition = tester.getTopLeft(find.text('Intern'));
      final incomingHeadingPosition = tester.getTopLeft(levelTitle);
      expect(tester.getTopLeft(roleTitle).dx, roleHeadingPosition.dx);
      expect(
        tester.getTopLeft(roleTitle).dy,
        greaterThan(roleHeadingPosition.dy),
      );
      expect(incomingHeadingPosition.dx, roleHeadingPosition.dx);
      expect(tester.getRect(illustration), illustrationBounds);
      expect(tester.getRect(progress), progressBounds);
      expect(tester.getSize(nextFill).width, inExclusiveRange(0, segmentWidth));
      final fade = tester.widget<FadeTransition>(
        find
            .ancestor(of: levelTitle, matching: find.byType(FadeTransition))
            .first,
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1));
      expect(
        tester.getTopLeft(find.text('Frontend Developer')).dx,
        lessThan(rolePosition.dx),
      );
      expect(tester.getTopLeft(next), footerPosition);
      await tester.pumpAndSettle();
      final levelPosition = tester.getTopLeft(find.text('Intern'));
      final levelHeadingPosition = tester.getTopLeft(levelTitle);
      expect(tester.getRect(illustration), illustrationBounds);
      expect(tester.getRect(progress), progressBounds);
      expect(tester.getSize(nextFill).width, closeTo(segmentWidth, .01));
      expect(incomingLevelPosition.dx, greaterThan(levelPosition.dx));
      expect(incomingHeadingPosition.dy, greaterThan(levelHeadingPosition.dy));
      expect(find.text('Frontend Developer'), findsNothing);
      expect(roleTitle, findsNothing);

      await tester.tap(previous);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final returningHeadingPosition = tester.getTopLeft(roleTitle);
      expect(returningHeadingPosition.dx, roleHeadingPosition.dx);
      expect(returningHeadingPosition.dy, greaterThan(roleHeadingPosition.dy));
      expect(tester.getRect(illustration), illustrationBounds);
      expect(tester.getRect(progress), progressBounds);
      expect(tester.getSize(nextFill).width, inExclusiveRange(0, segmentWidth));
      expect(tester.getTopLeft(levelTitle).dx, levelHeadingPosition.dx);
      expect(
        tester.getTopLeft(levelTitle).dy,
        greaterThan(levelHeadingPosition.dy),
      );
      expect(
        tester.getTopLeft(find.text('Frontend Developer')).dx,
        lessThan(rolePosition.dx),
      );
      expect(
        tester.getTopLeft(find.text('Intern')).dx,
        greaterThan(levelPosition.dx),
      );
      expect(tester.getTopLeft(next), footerPosition);
      await tester.pumpAndSettle();
      expect(find.text('Intern'), findsNothing);
      expect(tester.getRect(illustration), illustrationBounds);
      expect(tester.getSize(nextFill).width, 0);
      expect(find.text('Mục tiêu học tập'), findsNothing);
      expect(find.text('1/3'), findsNothing);
      expect(find.byKey(const ValueKey('onboarding-progress')), findsOneWidget);

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pump();
      expect(find.text('Intern'), findsOneWidget);
      expect(find.text('Frontend Developer'), findsNothing);
      expect(levelTitle, findsOneWidget);
      expect(roleTitle, findsNothing);
      expect(tester.getTopLeft(next), footerPosition);
      expect(tester.getRect(illustration), illustrationBounds);
      expect(tester.getSize(nextFill).width, closeTo(segmentWidth, .01));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Only options scroll while the heading and continue button stay fixed',
    (tester) async {
      tester.view.physicalSize = const Size(375, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, FakeOnboardingRepository());
      expect(find.text('IterPrep'), findsNothing);
      expect(find.text('Để sau'), findsNothing);
      final heading = find.byKey(const ValueKey('onboarding-heading'));
      final button = find.byKey(const ValueKey('onboarding-continue'));
      final headingPosition = tester.getTopLeft(heading);
      final buttonPosition = tester.getTopLeft(button);
      await tester.drag(find.byType(ListView), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels,
        greaterThan(0),
      );
      expect(tester.getTopLeft(heading), headingPosition);
      expect(tester.getTopLeft(button), buttonPosition);
      expect(tester.widget<Text>(heading).style?.fontFamily, 'GoogleSans');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'New account chooses three steps, retains draft on error, saves before home',
    (tester) async {
      final career = FakeOnboardingRepository();
      final container = await mount(tester, career);
      expect(find.byType(CareerOnboardingScreen), findsOneWidget);
      expect(
        tester
            .widget<GlassButton>(
              find.byKey(const ValueKey('onboarding-continue')),
            )
            .enabled,
        isFalse,
      );
      expect(career.saves, 0);
      await tapChoice(tester, 'Frontend Developer');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'Fresher');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'React');
      career.failSave = true;
      await tapChoice(tester, 'Hoàn tất');
      expect(find.textContaining('Chưa lưu được mục tiêu'), findsOneWidget);
      expect(container.read(onboardingProvider).technology, 'React');
      expect(career.current, isNull);

      career.failSave = false;
      career.pendingSave = Completer<void>();
      await tester.tap(find.text('Hoàn tất'));
      await tester.pump();
      expect(container.read(onboardingProvider).saving, isTrue);
      expect(
        tester
            .widget<GlassButton>(
              find.byKey(const ValueKey('onboarding-continue')),
            )
            .enabled,
        isFalse,
      );
      expect(career.saves, 2);
      career.pendingSave!.complete();
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/home',
      );
      expect(career.current?.frameworkId, 'frontend-v1');
      expect(
        container.read(preferencesProvider).getString('goal.v1'),
        'legacy-value',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Back preserves choices; changing role clears incompatible choices',
    (tester) async {
      final container = await mount(tester, FakeOnboardingRepository());
      final previous = find.byKey(const ValueKey('onboarding-previous'));
      expect(tester.widget<GlassButton>(previous).enabled, isFalse);
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(container.read(onboardingProvider).step, 0);
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/onboarding',
      );
      await tapChoice(tester, 'Frontend Developer');
      await tapChoice(tester, 'Tiếp tục');
      expect(tester.widget<GlassButton>(previous).enabled, isTrue);
      await tapChoice(tester, 'Fresher');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'React');
      await tapChoice(tester, 'Trước');
      expect(container.read(onboardingProvider).step, 1);
      await tapChoice(tester, 'Trước');
      expect(container.read(onboardingProvider).step, 0);
      expect(tester.widget<GlassButton>(previous).enabled, isFalse);
      expect(container.read(onboardingProvider).technology, 'React');
      await tapChoice(tester, 'Backend Developer');
      expect(container.read(onboardingProvider).technology, isNull);
      expect(container.read(onboardingProvider).level, isNull);
    },
  );

  testWidgets(
    'Missing published framework never enables save or creates a goal',
    (tester) async {
      final career = FakeOnboardingRepository()
        ..catalog = CareerCatalog.published([]);
      await mount(tester, career);
      await tapChoice(tester, 'Mobile Developer');
      await tapChoice(tester, 'Tiếp tục');
      await tapChoice(tester, 'Intern');
      await tapChoice(tester, 'Tiếp tục');
      expect(
        find.textContaining('Chưa có khung năng lực được công bố'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<GlassButton>(
              find.byKey(const ValueKey('onboarding-continue')),
            )
            .enabled,
        isFalse,
      );
      expect(career.saves, 0);
      expect(career.current, isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'Empty catalog illustration is centered and retry works dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        if (dark) {
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        final career = FakeOnboardingRepository();
        final published = career.catalog;
        career.catalog = CareerCatalog.published([]);
        await mount(tester, career, dark: dark);
        await tapChoice(tester, 'Backend Developer');
        await tapChoice(tester, 'Tiếp tục');
        await tapChoice(tester, 'Intern');
        await tapChoice(tester, 'Tiếp tục');
        final illustration = find.byKey(
          const ValueKey('onboarding-catalog-illustration'),
        );
        expect(illustration, findsOneWidget);
        expect(tester.getCenter(illustration).dx, closeTo(375 / 2, .01));
        final message = find.textContaining(
          'Chưa có khung năng lực được công bố',
        );
        expect(tester.widget<Text>(message).textAlign, TextAlign.center);
        expect(find.text('Mục tiêu này chưa sẵn sàng'), findsOneWidget);
        expect(career.saves, 0);
        expect(tester.takeException(), isNull);
        await tapChoice(tester, 'Tải lại');
        expect(illustration, findsOneWidget);
        expect(career.saves, 0);
        career.catalog = published;
        await tapChoice(tester, 'Tải lại');
        expect(illustration, findsNothing);
        expect(find.text('Python'), findsOneWidget);
        expect(career.current, isNull);
        expect(career.saves, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Existing goal bypasses onboarding; read failure waits for a retry',
    (tester) async {
      final career = FakeOnboardingRepository()
        ..current = const CareerGoal(
          role: 'Frontend Developer',
          level: 'Fresher',
          technology: 'React',
          frameworkId: 'frontend-v1',
        );
      final container = await mount(tester, career);
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/home',
      );
      expect(find.byType(CareerOnboardingScreen), findsNothing);
      career.current = null;
      career.failRead = true;
      container.invalidate(goalRefreshProvider);
      container.read(routerProvider).go('/start');
      await tester.pumpAndSettle();
      expect(find.byType(CareerOnboardingScreen), findsNothing);
      expect(find.text('Chưa tải được mục tiêu của bạn.'), findsOneWidget);
      career.failRead = false;
      await tapChoice(tester, 'Thử lại');
      expect(find.byType(CareerOnboardingScreen), findsOneWidget);
    },
  );

  for (final (size, dark, scale) in [
    (const Size(375, 812), false, 1.0),
    (const Size(390, 844), true, 1.0),
    (const Size(844, 390), false, 2.0),
    (const Size(375, 812), false, 3.0),
  ]) {
    testWidgets(
      'Role selection stays usable at $size dark=$dark scale=$scale',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await mount(tester, FakeOnboardingRepository(), dark: dark);
        await tapChoice(tester, 'QA / Tester');
        await tester.tap(find.byKey(const ValueKey('onboarding-continue')));
        await tester.pumpAndSettle();
        await tapChoice(tester, 'Fresher');
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _FailingCatalogRepository extends FakeOnboardingRepository {
  bool failCatalog = true;

  @override
  Future<CareerCatalog> fetchCatalog() async {
    if (failCatalog) throw StateError('Synthetic catalog network failure');
    return super.fetchCatalog();
  }
}

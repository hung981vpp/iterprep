import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/app/startup.dart';
import 'package:iterprep/features/home/presentation/home_screen.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/app/startup_screen.dart';
import 'package:iterprep/app/startup_services.dart';
import 'package:iterprep/features/auth/presentation/auth_screen.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';

import '../support/fake_auth_repository.dart';

void main() {
  Future<void> decodeLogo(WidgetTester tester) async {
    // Image decoding uses real async work, outside the test's animation clock.
    await tester.runAsync(
      () => precacheImage(
        StartupScreen.logoImage,
        tester.element(find.byType(StartupScreen)),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<StartupServices> services({bool signedIn = false}) async {
    SharedPreferences.setMockInitialValues({});
    final repository = FakeAuthRepository();
    if (signedIn) repository.signedIn();
    addTearDown(repository.dispose);
    return StartupServices(
      preferences: await SharedPreferences.getInstance(),
      auth: repository,
    );
  }

  testWidgets('Intro and initialization both finish before opening login', (
    tester,
  ) async {
    final pending = Completer<StartupServices>();
    await tester.pumpWidget(AppStartup(load: () => pending.future));
    await decodeLogo(tester);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byType(StartupScreen), findsOneWidget);
    expect(find.text('Đang chuẩn bị…'), findsNothing);
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Đăng nhập với Google'), findsNothing);

    pending.complete(await services());
    await tester.pumpAndSettle();
    expect(find.byType(StartupScreen), findsNothing);
    expect(find.text('Đăng nhập với Google'), findsOneWidget);
    expect(find.text('Đăng nhập với GitHub'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Only a centered logo grows then shrinks on the brand background',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      var finished = false;
      await tester.pumpWidget(
        CupertinoApp(
          home: StartupScreen(
            loading: true,
            onIntroFinished: () => finished = true,
          ),
        ),
      );
      await decodeLogo(tester);
      final logo = find.byKey(const ValueKey('startup-logo-scale'));
      double scale() => tester.widget<ScaleTransition>(logo).scale.value;
      expect(tester.getCenter(logo), const Offset(187.5, 406));
      expect(
        tester
            .widget<CupertinoPageScaffold>(find.byType(CupertinoPageScaffold))
            .backgroundColor,
        const Color(0xFF8C492D),
      );
      expect(find.byType(Text), findsNothing);
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
      expect(scale(), 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(scale(), closeTo(1.18, .001));
      expect(finished, isFalse);
      await tester.pump(const Duration(milliseconds: 600));
      expect(scale(), closeTo(.9, .001));
      expect(finished, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Cached session opens home after the intro, not on resume', (
    tester,
  ) async {
    final ready = await services(signedIn: true);
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(ready.preferences),
          authRepositoryProvider.overrideWithValue(ready.auth),
          goalRefreshProvider.overrideWith(
            (ref) async => const CareerGoal(
              role: 'Backend Developer',
              level: 'Fresher',
              technology: 'Python',
            ),
          ),
        ],
        child: AppStartup(
          load: () async {
            calls++;
            return ready;
          },
        ),
      ),
    );
    await decodeLogo(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(StartupScreen), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(StartupScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(StartupScreen), findsNothing);
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Welcome is prebuilt while the intro visibly fades away', (
    tester,
  ) async {
    final ready = await services();
    await tester.pumpWidget(AppStartup(load: () async => ready));
    await decodeLogo(tester);
    await tester.pump();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(StartupScreen), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 350));
    final fade = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byKey(const ValueKey('startup-fade')),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fade.opacity.value, allOf(greaterThan(.1), lessThan(.9)));
    expect(find.byType(StartupScreen), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(StartupScreen), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Startup failure offers retry without an endless spinner', (
    tester,
  ) async {
    final ready = await services();
    var calls = 0;
    await tester.pumpWidget(
      AppStartup(
        load: () async {
          if (++calls == 1) throw StateError('private error detail');
          return ready;
        },
      ),
    );
    await decodeLogo(tester);
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.textContaining('private error'), findsNothing);
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Đăng nhập với Google'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Incoming callback route survives startup', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue =
        '/auth/callback?code=callback-test';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final ready = await services();
    await tester.pumpWidget(AppStartup(load: () async => ready));
    await decodeLogo(tester);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LoginScreen)),
    );
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/auth/callback',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reduced motion skips intro and supports small landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(568, 320);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final pending = Completer<StartupServices>();
    await tester.pumpWidget(AppStartup(load: () => pending.future));
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.takeException(), isNull);

    pending.complete(await services());
    await tester.pump();
    await tester.pump();
    expect(find.byType(StartupScreen), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

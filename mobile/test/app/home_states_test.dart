import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/app/startup_screen.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/profile/presentation/appearance_controller.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_adapter.dart';
import '../support/fake_auth_repository.dart';

/// Home must tell "the server confirmed nothing is saved" apart from "the
/// server could not be asked". Every response here is an isolated fixture; no
/// real backend, credential or account is involved.

const captureKey = ValueKey('home-state-capture');

Future<void> loadFonts() async {
  await (FontLoader('BeVietnamPro')
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf')))
      .load();
  await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      ))
      .load();
}

Future<void> capture(WidgetTester tester, String name) async {
  if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] != '1') return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(captureKey),
  );
  await tester.runAsync(() async {
    final out = Directory('../tmp/stage1-screenshots/after');
    await out.create(recursive: true);
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('${out.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

const framework = {
  'id': 'f1',
  'role': 'Backend Developer',
  'level': 'INTERN',
  'technology_name': 'Python',
  'version': 1,
  'skills': [
    {'name': 'SQL'},
  ],
};

ResponseBody Function(RequestOptions) emptyServer() =>
    (request) => jsonResponse({'items': [], 'next_cursor': null});

ResponseBody Function(RequestOptions) goalServer() => (request) {
  if (request.uri.path.endsWith('/assessments/current')) {
    return jsonResponse(null);
  }
  return jsonResponse({
    'items': [
      {'id': 'g1', 'is_current': true, 'framework': framework},
    ],
    'next_cursor': null,
  });
};

ResponseBody Function(RequestOptions) unavailableServer() =>
    (request) => jsonResponse({
      'detail': {'code': 'service_unavailable'},
    }, status: 503);

Future<ProviderContainer> mountHome(
  WidgetTester tester,
  ResponseBody Function(RequestOptions) respond, {
  bool dark = false,
  bool signedIn = true,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({'dark': dark});
  final auth = FakeAuthRepository();
  if (signedIn) auth.signedIn();
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
    ..httpClientAdapter = ApiAdapter(respond);
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(
        await SharedPreferences.getInstance(),
      ),
      authRepositoryProvider.overrideWithValue(auth),
      apiClientProvider.overrideWith(
        (ref) => ApiClient(dio, auth, ref.watch(apiUserIdProvider)),
      ),
    ],
  );
  addTearDown(() async {
    container.dispose();
    dio.close();
    await auth.dispose();
  });
  await tester.pumpWidget(
    RepaintBoundary(
      key: captureKey,
      child: UncontrolledProviderScope(
        container: container,
        child: const IterPrepApp(),
      ),
    ),
  );
  container.read(routerProvider).go('/home');
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(loadFonts);

  group('Home data states', () {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';

      testWidgets('503 is shown as unavailable, never as "no data" ($mode)', (
        tester,
      ) async {
        await mountHome(tester, unavailableServer(), dark: dark);
        expect(find.text('Máy chủ tạm ngưng (503)'), findsOneWidget);
        expect(find.text('Chưa kiểm tra được mục tiêu'), findsOneWidget);
        expect(find.text('Thử kết nối lại'), findsOneWidget);
        expect(find.text('Máy chủ chưa khả dụng'), findsNWidgets(2));
        expect(find.text('Chưa có dữ liệu'), findsNothing);
        expect(find.text('Chưa có đánh giá'), findsNothing);
        expect(find.text('Bạn muốn trở thành ai?'), findsNothing);
        expect(find.text('Chọn mục tiêu nghề nghiệp'), findsNothing);
        expect(tester.takeException(), isNull);
        await capture(tester, 'fixture-mobile-home-503-$mode');
      });

      testWidgets(
        'a confirmed empty answer says there is no goal yet ($mode)',
        (tester) async {
          await mountHome(tester, emptyServer(), dark: dark);
          expect(find.text('Bạn muốn trở thành ai?'), findsOneWidget);
          expect(find.text('Chọn mục tiêu nghề nghiệp'), findsOneWidget);
          expect(find.text('Chưa có đánh giá'), findsOneWidget);
          expect(find.text('Chưa có dữ liệu'), findsOneWidget);
          expect(find.textContaining('503'), findsNothing);
          expect(find.text('Máy chủ chưa khả dụng'), findsNothing);
          expect(tester.takeException(), isNull);
          await capture(tester, 'fixture-mobile-home-empty-$mode');
        },
      );

      testWidgets('a saved goal is shown from the server answer ($mode)', (
        tester,
      ) async {
        await mountHome(tester, goalServer(), dark: dark);
        expect(find.text('Backend Developer'), findsWidgets);
        expect(find.text('Intern · Python'), findsOneWidget);
        expect(find.text('Xem điều kiện đánh giá'), findsOneWidget);
        expect(find.text('Máy chủ tạm ngưng (503)'), findsNothing);
        expect(tester.takeException(), isNull);
        await capture(tester, 'fixture-mobile-home-goal-$mode');
      });
    }

    testWidgets('503 stays readable at 2x text on a narrow screen', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mountHome(
        tester,
        unavailableServer(),
        dark: true,
        size: const Size(320, 740),
      );
      expect(find.text('Máy chủ tạm ngưng (503)'), findsOneWidget);
      expect(find.text('Chưa có dữ liệu'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('login fixture screenshots', () {
    for (final dark in [false, true]) {
      testWidgets('login ${dark ? "dark" : "light"}', (tester) async {
        final container = await mountHome(
          tester,
          emptyServer(),
          dark: dark,
          signedIn: false,
        );
        container.read(routerProvider).go('/login');
        await tester.pumpAndSettle();
        expect(find.text('Đăng nhập với Google'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await capture(
          tester,
          'fixture-mobile-login-${dark ? "dark" : "light"}',
        );
      });
    }
  });

  group('system bars', () {
    test('overlay style follows the theme and stays transparent', () {
      for (final brightness in Brightness.values) {
        final style = appSystemOverlayStyle(brightness);
        final icons = brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark;
        expect(style.statusBarColor, const Color(0x00000000));
        expect(style.systemNavigationBarColor, const Color(0x00000000));
        expect(style.systemNavigationBarDividerColor, const Color(0x00000000));
        expect(style.statusBarIconBrightness, icons);
        expect(style.systemNavigationBarIconBrightness, icons);
        expect(style.systemStatusBarContrastEnforced, isFalse);
        expect(style.systemNavigationBarContrastEnforced, isFalse);
      }
    });

    testWidgets('the splash draws light icons over terracotta, edge to edge', (
      tester,
    ) async {
      await tester.pumpWidget(
        CupertinoApp(
          home: StartupScreen(loading: true, onIntroFinished: () {}),
        ),
      );
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.descendant(
          of: find.byType(StartupScreen),
          matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        ),
      );
      expect(region.value.statusBarColor, const Color(0x00000000));
      expect(region.value.systemNavigationBarColor, const Color(0x00000000));
      expect(region.value.statusBarIconBrightness, Brightness.light);
      expect(region.value.systemNavigationBarIconBrightness, Brightness.light);
      expect(region.value.systemNavigationBarContrastEnforced, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final dark in [false, true]) {
      testWidgets('the app keeps system bars in step with the theme '
          '(dark=$dark)', (tester) async {
        final container = await mountHome(
          tester,
          emptyServer(),
          dark: dark,
          signedIn: false,
        );
        Brightness theme() => CupertinoTheme.brightnessOf(
          tester.element(find.byType(Navigator).first),
        );
        SystemUiOverlayStyle outer() => tester
            .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
              find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first
            .value;
        expect(theme(), dark ? Brightness.dark : Brightness.light);
        expect(outer(), appSystemOverlayStyle(theme()));
        for (final route in ['/login', '/onboarding', '/home']) {
          container.read(routerProvider).go(route);
          await tester.pumpAndSettle();
          expect(outer(), appSystemOverlayStyle(theme()), reason: route);
        }
        // Switching the theme live must flip the bar icons as well.
        await container.read(brightnessProvider.notifier).setDark(!dark);
        await tester.pumpAndSettle();
        expect(
          outer(),
          appSystemOverlayStyle(dark ? Brightness.light : Brightness.dark),
        );
        expect(theme(), dark ? Brightness.light : Brightness.dark);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

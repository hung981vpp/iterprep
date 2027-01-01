import 'dart:async';
import 'dart:convert';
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
import 'package:iterprep/features/competency/presentation/competency_screen.dart';
import 'package:iterprep/features/learning/presentation/learning_screen.dart';
import 'package:iterprep/features/profile/presentation/appearance_controller.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/home/presentation/widgets/home_header.dart';
import 'package:iterprep/features/notifications/presentation/notifications_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_adapter.dart';
import '../support/fake_auth_repository.dart';

/// Home must tell "the server confirmed nothing is saved" apart from "the
/// server could not be asked". Every response here is an isolated fixture; no
/// real backend, credential or account is involved.

const captureKey = ValueKey('home-state-capture');

Future<void> loadFonts() async {
  await (FontLoader(
    'GoogleSans',
  )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();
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
    final out = Directory('../output/research/home-refresh');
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

/// Paths requested since the last [mountHome].
final requestLog = <String>[];

ResponseBody Function(RequestOptions) emptyServer() =>
    (request) => jsonResponse({'items': [], 'next_cursor': null});

ResponseBody Function(RequestOptions) goalServer() => (request) {
  if (request.uri.path.endsWith('/goals/g1/assessments')) {
    return jsonResponse([]);
  }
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
  FutureOr<ResponseBody> Function(RequestOptions) respond, {
  bool dark = false,
  bool signedIn = true,
  bool settle = true,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  requestLog.clear();
  SharedPreferences.setMockInitialValues({'dark': dark});
  final auth = FakeAuthRepository();
  if (signedIn) auth.signedIn();
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
    ..httpClientAdapter = ApiAdapter((request) {
      expect(
        request.method,
        'GET',
        reason: 'Home reads must not dispatch mutations',
      );
      requestLog.add(request.uri.path);
      return respond(request);
    });
  final container = ProviderContainer(
    overrides: [
      homeSalutationProvider.overrideWith(
        (ref) => Stream.value('Chào buổi tối'),
      ),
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
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // A pending request intentionally keeps the loading indicator animating.
    // Wait for Auth/router microtasks without waiting for that spinner to stop.
    for (
      var frame = 0;
      frame < 20 && find.text('Đang tải mục tiêu…').evaluate().isEmpty;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  return container;
}

void main() {
  setUpAll(loadFonts);

  test(
    'Home salutation follows morning, noon, afternoon and evening boundaries',
    () {
      for (final entry in {
        0: 'Chào buổi tối',
        4: 'Chào buổi tối',
        5: 'Chào buổi sáng',
        10: 'Chào buổi sáng',
        11: 'Chào buổi trưa',
        13: 'Chào buổi trưa',
        14: 'Chào buổi chiều',
        17: 'Chào buổi chiều',
        18: 'Chào buổi tối',
        23: 'Chào buổi tối',
      }.entries) {
        expect(homeSalutation(entry.key), entry.value);
      }
    },
  );

  group('Home data states', () {
    for (final foreign in [false, true]) {
      testWidgets(
        'dashboard scopes an exploratory question count to its own goal (foreign=$foreign)',
        (tester) async {
          final raw =
              (jsonDecode(
                    File('test/fixtures/assessment_contract.json')
                        .readAsStringSync(),
                  ) as Map)['active']
                  as Map;
          raw['goal_id'] = foreign ? 'other-goal' : 'g1';
          raw['answered_count'] = 7;
          raw['measurement_mode'] = 'EXPLORATORY';
          await mountHome(tester, (request) {
            if (request.uri.path.endsWith('/assessments/current')) {
              return jsonResponse(raw);
            }
            if (request.uri.path.endsWith('/goals/g1/assessments')) {
              return jsonResponse([
                {
                  'id': 'history-1',
                  'mode': 'INITIAL',
                  'baseline_id': null,
                  'status': 'COMPLETED',
                  'created_at': '2026-01-02T09:00:00Z',
                  'finished_at': '2026-01-02T09:10:00Z',
                },
              ]);
            }
            return goalServer()(request);
          });
          expect(find.text('7'), foreign ? findsNothing : findsOneWidget);
          expect(
            find.text('Tiếp tục đánh giá'),
            foreign ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('Phiên thăm dò'),
            foreign ? findsNothing : findsOneWidget,
          );
          if (foreign) expect(find.text('Phiên khác'), findsOneWidget);
          expect(find.textContaining('Hoàn thành ·'), findsOneWidget);
          expect(find.text('Chưa có phiên đánh giá'), findsNothing);
          await capture(
            tester,
            'fixture-dashboard-${foreign ? "foreign" : "exploratory"}',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
    testWidgets(
      'dashboard read failures never become zero counts or an empty history',
      (tester) async {
        await mountHome(tester, (request) {
          if (request.uri.path.endsWith('/assessments/current') ||
              request.uri.path.endsWith('/goals/g1/assessments')) {
            return unavailableServer()(request);
          }
          return goalServer()(request);
        });
        expect(find.text('Chưa mở'), findsNothing);
        expect(find.text('0'), findsNothing);
        expect(find.text('Chưa tải được hoạt động.'), findsOneWidget);
        expect(find.text('Chưa có phiên đánh giá'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
    for (final dark in [false, true]) {
      testWidgets(
        'curved banner reaches screen edges and clears the status bar dark=$dark',
        (tester) async {
          tester.view.padding = const FakeViewPadding(top: 44);
          addTearDown(tester.view.resetPadding);
          await mountHome(
            tester,
            goalServer(),
            dark: dark,
            size: const Size(375, 812),
          );
          final banner = tester.getRect(find.byType(HomeHeader));
          final appBar = tester.getRect(find.byType(HomeNavigationBar));
          expect(banner.left, 0);
          expect(appBar.top, 0);
          expect(banner.top, appBar.bottom);
          expect(banner.width, 375);
          expect(find.byKey(const ValueKey('home-profile')), findsNothing);
          expect(
            find.byKey(const ValueKey('home-header-assistant')),
            findsNothing,
          );
          expect(
            find.text('Một bước nhỏ, gần hơn với mục tiêu.'),
            findsNothing,
          );
          expect(
            tester.getRect(find.byKey(const ValueKey('home-greeting'))).top,
            greaterThanOrEqualTo(44),
          );
          final bell = tester.getRect(
            find.byKey(const ValueKey('home-notifications')),
          );
          expect(bell.top, greaterThanOrEqualTo(44));
          expect(bell.width, greaterThanOrEqualTo(44));
          expect(bell.height, greaterThanOrEqualTo(44));
          final bars = tester
              .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
                find.byKey(const ValueKey('home-page-system-bars')),
              )
              .value;
          expect(bars.statusBarIconBrightness, Brightness.light);
          expect(
            bars.systemNavigationBarIconBrightness,
            dark ? Brightness.light : Brightness.dark,
          );
          final surface = dark
              ? AppColors.homeHeaderSurface.darkColor
              : AppColors.homeHeaderSurface.color;
          final contrast =
              (AppColors.brandCream.computeLuminance() + .05) /
              (surface.computeLuminance() + .05);
          expect(contrast, greaterThanOrEqualTo(4.5));
          final backing = find.byKey(const ValueKey('home-status-bar-backing'));
          expect(tester.getRect(backing), const Rect.fromLTWH(0, 0, 375, 44));
          await tester.ensureVisible(
            find.byKey(const ValueKey('home-history')),
          );
          await tester.pumpAndSettle();
          expect(tester.getRect(backing), const Rect.fromLTWH(0, 0, 375, 44));
          expect(
            tester.widget<ColoredBox>(backing).color.toARGB32(),
            surface.toARGB32(),
          );
          final scroll = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          scroll.position.jumpTo(0);
          await tester.pumpAndSettle();
          final pull = await tester.startGesture(
            tester.getCenter(find.byType(HomeHeader)),
          );
          await pull.moveBy(const Offset(0, 30));
          await tester.pump();
          await pull.moveBy(const Offset(0, 240));
          await tester.pump();
          final pulledBanner = tester.getRect(find.byType(HomeHeader));
          expect(pulledBanner.top, greaterThan(appBar.bottom));
          expect(tester.getRect(find.byType(HomeNavigationBar)), appBar);
          final refreshSurface = tester.getRect(
            find.byKey(const ValueKey('home-pull-refresh')),
          );
          final backingRect = tester.getRect(backing);
          expect(refreshSurface.top, lessThanOrEqualTo(appBar.bottom));
          expect(
            refreshSurface.bottom > backingRect.bottom
                ? refreshSurface.bottom
                : backingRect.bottom,
            greaterThanOrEqualTo(pulledBanner.top),
          );
          await capture(
            tester,
            'fixture-mobile-home-pull-${dark ? "dark" : "light"}',
          );
          await pull.up();
          await tester.pumpAndSettle();
          expect(tester.getRect(backing).height, closeTo(44, .1));
          expect(tester.takeException(), isNull);
        },
      );
    }
    testWidgets(
      'the greeting follows Auth without requesting a profile or retaining the prior name',
      (tester) async {
        final container = await mountHome(tester, goalServer());
        expect(find.text('Chào buổi tối, Người học!'), findsOneWidget);
        final auth =
            container.read(authRepositoryProvider) as FakeAuthRepository;
        auth.emit(const AuthSnapshot());
        await tester.pumpAndSettle();
        expect(find.text('Chào buổi tối!'), findsOneWidget);
        expect(find.text('Chào buổi tối, Người học!'), findsNothing);
        expect(find.byType(CupertinoSliverRefreshControl), findsNothing);
        expect(requestLog.where((path) => path.contains('/me')), isEmpty);
      },
    );
    for (final fails in [false, true]) {
      testWidgets(
        'pull refresh shows loading until the real goal read finishes (fails=$fails)',
        (tester) async {
          var reads = 0;
          final release = Completer<void>();
          final container = await mountHome(tester, (request) async {
            if (request.uri.path.endsWith('/goals')) {
              reads++;
              if (reads > 1) {
                await release.future;
                if (fails) return unavailableServer()(request);
              }
            }
            return goalServer()(request);
          });
          expect(reads, 1);
          final drag = await tester.startGesture(
            tester.getCenter(find.byType(HomeHeader)),
          );
          await drag.moveBy(const Offset(0, 30));
          await tester.pump();
          await drag.moveBy(const Offset(0, 300));
          await tester.pump();
          await drag.up();
          for (var frame = 0; frame < 20 && reads < 2; frame++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(reads, 2);
          expect(container.read(goalRefreshProvider).isLoading, isTrue);
          final spinner = find.descendant(
            of: find.byType(CupertinoSliverRefreshControl),
            matching: find.byType(CupertinoActivityIndicator),
          );
          expect(spinner, findsOneWidget);
          expect(
            tester.widget<CupertinoActivityIndicator>(spinner).animating,
            isTrue,
          );
          expect(find.text('Backend Developer'), findsWidgets);
          await capture(
            tester,
            'fixture-mobile-home-refresh-${fails ? "error-pending" : "pending"}',
          );
          if (fails) {
            await tester.pump(const Duration(seconds: 2));
            expect(spinner, findsOneWidget);
          }
          release.complete();
          await tester.pump();
          if (!fails) {
            await tester.pump(const Duration(milliseconds: 700));
            expect(spinner, findsOneWidget);
          }
          await tester.pumpAndSettle();
          expect(reads, 2);
          expect(container.read(goalRefreshProvider).hasError, fails);
          expect(spinner, findsNothing);
          if (fails) {
            expect(find.text('Máy chủ tạm ngưng (503)'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
    void expectNeutralShortcuts() {
      expect(find.byKey(const ValueKey('home-nav-competency')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-nav-learning')), findsOneWidget);
      expect(find.text('Hồ sơ năng lực'), findsOneWidget);
      expect(find.text('Lộ trình học'), findsOneWidget);
      // Home must never claim assessment results or learning progress are
      // empty: the goal API cannot prove either.
      expect(find.text('Chưa có đánh giá'), findsNothing);
      expect(find.text('Chưa có dữ liệu'), findsNothing);
      expect(find.text('—'), findsNothing);
      expect(find.textContaining('đang được chuẩn bị'), findsNothing);
    }

    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';

      testWidgets('503 is shown as unavailable, never as "no data" ($mode)', (
        tester,
      ) async {
        await mountHome(tester, unavailableServer(), dark: dark);
        expect(find.text('Máy chủ tạm ngưng (503)'), findsOneWidget);
        expect(find.text('Chưa kiểm tra được mục tiêu'), findsOneWidget);
        expect(find.text('Thử kết nối lại'), findsOneWidget);
        expect(requestLog, ['/v1/goals']);
        expect(find.text('Bạn muốn trở thành ai?'), findsNothing);
        expect(find.text('Chọn mục tiêu nghề nghiệp'), findsNothing);
        expectNeutralShortcuts();
        expect(tester.takeException(), isNull);
        await capture(tester, 'fixture-mobile-home-503-$mode');
      });

      testWidgets('a confirmed empty goal list invites choosing a goal '
          '($mode)', (tester) async {
        await mountHome(tester, emptyServer(), dark: dark);
        expect(find.text('Bạn muốn trở thành ai?'), findsOneWidget);
        expect(find.text('Chọn mục tiêu nghề nghiệp'), findsOneWidget);
        expect(find.textContaining('503'), findsNothing);
        expect(find.text('Lỗi kết nối máy chủ'), findsNothing);
        expectNeutralShortcuts();
        expect(tester.takeException(), isNull);
        await capture(tester, 'fixture-mobile-home-empty-$mode');
      });

      testWidgets(
        'a saved goal keeps neutral shortcuts when optional learning reads fail ($mode)',
        (tester) async {
          final container = await mountHome(tester, goalServer(), dark: dark);
          expect(find.text('Backend Developer'), findsWidgets);
          expect(find.text('Intern · Python'), findsOneWidget);
          expect(find.text('Xem điều kiện đánh giá'), findsOneWidget);
          expect(find.text('Máy chủ tạm ngưng (503)'), findsNothing);
          expectNeutralShortcuts();
          expect(requestLog, isNotEmpty);
          expect(
            requestLog,
            unorderedEquals([
              '/v1/goals',
              '/v1/catalog/frameworks/f1',
              '/v1/assessments/current',
              '/v1/goals/g1/assessments',
            ]),
            reason: 'Dashboard reads reuse existing repositories and never dispatch commands or AI work',
          );
          expect(tester.takeException(), isNull);
          await capture(tester, 'fixture-mobile-home-goal-$mode');
          final emptyAction = find.byKey(
            const ValueKey('home-activity-assessment'),
          );
          await tester.ensureVisible(emptyAction);
          await tester.pumpAndSettle();
          expect(find.text('Chưa có phiên đánh giá'), findsOneWidget);
          expect(emptyAction.hitTestable(), findsOneWidget);
          await capture(tester, 'fixture-home-activity-empty-$mode');
          await tester.tap(emptyAction);
          await tester.pumpAndSettle();
          expect(container.read(routerProvider).state.uri.path, '/assessment');
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('loading says "checking", not "no data" ($mode)', (
        tester,
      ) async {
        final release = Completer<void>();
        await mountHome(
          tester,
          (request) async {
            await release.future;
            return jsonResponse({'items': [], 'next_cursor': null});
          },
          dark: dark,
          settle: false,
        );
        expect(find.text('Đang đồng bộ mục tiêu'), findsOneWidget);
        expect(find.text('Đang tải mục tiêu…'), findsOneWidget);
        expect(find.text('Đang kiểm tra…'), findsOneWidget);
        expect(find.text('Bạn muốn trở thành ai?'), findsNothing);
        expectNeutralShortcuts();
        await capture(tester, 'fixture-mobile-home-loading-$mode');
        release.complete();
        await tester.pumpAndSettle();
        expect(find.text('Bạn muốn trở thành ai?'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a lost connection is not reported as a 503', (tester) async {
      await mountHome(
        tester,
        (request) => throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(find.text('Lỗi kết nối máy chủ'), findsOneWidget);
      expect(
        find.text('Chưa kết nối được máy chủ. Vui lòng thử lại.'),
        findsOneWidget,
      );
      expect(find.text('Chưa kiểm tra được mục tiêu'), findsOneWidget);
      expect(find.text('Thử kết nối lại'), findsOneWidget);
      expect(find.text('Máy chủ tạm ngưng (503)'), findsNothing);
      expect(find.text('Bạn muốn trở thành ai?'), findsNothing);
      expectNeutralShortcuts();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the shortcuts open the competency and learning screens', (
      tester,
    ) async {
      final container = await mountHome(tester, goalServer());
      Future<void> open(String key, Type screen) async {
        container.read(routerProvider).go('/home');
        await tester.pumpAndSettle();
        final card = find.byKey(ValueKey(key));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.byType(screen), findsOneWidget, reason: key);
      }

      await open('home-nav-competency', CompetencyScreen);
      await open('home-nav-learning', LearningScreen);
    });
    for (final server in {
      '503': unavailableServer(),
      'saved goal': goalServer(),
    }.entries) {
      testWidgets(
        '${server.key} stays readable at 2x text on a narrow screen',
        (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await mountHome(
            tester,
            server.value,
            dark: true,
            size: const Size(320, 740),
          );
          expectNeutralShortcuts();
          expect(tester.takeException(), isNull);
        },
      );
    }
    for (final size in [const Size(375, 812), const Size(812, 375)]) {
      for (final dark in [false, true]) {
        testWidgets(
          'Home fits $size dark=$dark with large text and reduced motion',
          (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = 2;
            tester.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
            await mountHome(tester, goalServer(), dark: dark, size: size);
            expectNeutralShortcuts();
            expect(find.text('Xem điều kiện đánh giá'), findsOneWidget);
            final lastLink = find.byKey(const ValueKey('home-history'));
            await tester.ensureVisible(lastLink);
            await tester.pumpAndSettle();
            expect(lastLink.hitTestable(), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
    testWidgets('Home assistant card opens its existing route', (tester) async {
      final container = await mountHome(tester, goalServer());
      for (final entry in {'home-nav-assistant': '/ai'}.entries) {
        container.read(routerProvider).go('/home');
        await tester.pumpAndSettle();
        // The shell restores the previous scroll position. Reveal the banner
        // before looking up its lazily built actions on the next visit.
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
        final shortcut = find.byKey(ValueKey(entry.key));
        await tester.ensureVisible(shortcut);
        await tester.pumpAndSettle();
        await tester.tap(shortcut);
        await tester.pumpAndSettle();
        expect(container.read(routerProvider).state.uri.path, entry.value);
        expect(tester.takeException(), isNull);
      }
    });
  });
  group('Notifications destination', () {
    testWidgets(
      'the bell opens notifications and Back restores Home without API dispatch',
      (tester) async {
        final container = await mountHome(tester, goalServer());
        final before = List<String>.of(requestLog);
        await tester.tap(find.byKey(const ValueKey('home-notifications')));
        await tester.pumpAndSettle();
        expect(container.read(routerProvider).state.uri.path, '/notifications');
        expect(find.byType(NotificationsScreen), findsOneWidget);
        expect(find.text('Thông báo sắp có mặt'), findsOneWidget);
        expect(find.byKey(const ValueKey('main-flat-tabs')), findsNothing);
        expect(requestLog, before);
        await tester.tap(find.byType(CupertinoNavigationBarBackButton));
        await tester.pumpAndSettle();
        expect(container.read(routerProvider).state.uri.path, '/home');
        expect(find.byType(HomeHeader), findsOneWidget);
        expect(requestLog, before);
      },
    );
    testWidgets(
      'a guest deep link has a working Home fallback and no inbox requests',
      (tester) async {
        final container = await mountHome(
          tester,
          emptyServer(),
          signedIn: false,
        );
        final before = List<String>.of(requestLog);
        container.read(routerProvider).go('/notifications');
        await tester.pumpAndSettle();
        expect(find.byType(NotificationsScreen), findsOneWidget);
        expect(requestLog, before);
        await tester.tap(find.byType(CupertinoNavigationBarBackButton));
        await tester.pumpAndSettle();
        expect(container.read(routerProvider).state.uri.path, '/home');
        expect(tester.takeException(), isNull);
      },
    );
    for (final config in [
      (size: const Size(375, 812), dark: false, scale: 1.0),
      (size: const Size(320, 740), dark: true, scale: 2.0),
      (size: const Size(812, 375), dark: false, scale: 2.0),
    ]) {
      testWidgets('Notifications adapts and Home action works $config', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = config.scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = await mountHome(
          tester,
          goalServer(),
          dark: config.dark,
          size: config.size,
        );
        final before = List<String>.of(requestLog);
        container.read(routerProvider).go('/notifications');
        await tester.pumpAndSettle();
        expect(find.text('Thông báo sắp có mặt'), findsOneWidget);
        expect(find.byType(CupertinoActivityIndicator), findsNothing);
        expect(requestLog, before);
        expect(tester.takeException(), isNull);
        await capture(
          tester,
          'fixture-notifications-${config.dark ? "dark" : "light"}-${config.size.width.toInt()}',
        );
        final home = find.text('Về Trang chủ');
        await tester.ensureVisible(home);
        await tester.pumpAndSettle();
        await tester.tap(home);
        await tester.pumpAndSettle();
        expect(container.read(routerProvider).state.uri.path, '/home');
        expect(tester.takeException(), isNull);
      });
    }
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

import 'dart:async';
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
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/features/auth/auth.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/career/presentation/goal_history_screen.dart';
import 'package:iterprep/features/career/presentation/onboarding_screen.dart';
import 'package:iterprep/features/profile/domain/account_profile.dart';
import 'package:iterprep/features/profile/profile_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';

const captureKey = ValueKey('profile-capture');
const selectedGoal = CareerGoal(
  id: 'synthetic-goal',
  role: 'Backend Developer',
  level: 'Fresher',
  technology: 'Python',
  isCurrent: true,
);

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

  Future<(ProviderContainer, SharedPreferences)> mount(
    WidgetTester t, {
    bool dark = false,
    bool guest = false,
    double scale = 1,
    Size size = const Size(390, 844),
    Future<CareerGoal?> Function()? loadGoal,
    bool settle = true,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'dark': dark});
    final preferences = await SharedPreferences.getInstance();
    final auth = FakeAuthRepository();
    if (!guest) {
      auth.current = const AuthSnapshot(
        account: AuthAccount(
          id: 'synthetic-profile',
          displayName: 'An Nguyễn',
          email: 'an@example.test',
        ),
      );
    }
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'))
      ..httpClientAdapter = ApiAdapter(
        (r) => jsonResponse(
          r.path.endsWith('/me')
              ? {
                  'id': 'synthetic-profile',
                  'display_name': 'An Nguyễn',
                  'email': 'an@example.test',
                  'roles': ['learner'],
                }
              : {'items': [], 'next_cursor': null},
        ),
      );
    final container = ProviderContainer(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        authRepositoryProvider.overrideWithValue(auth),
        goalRefreshProvider.overrideWith(
          (_) async => loadGoal == null ? selectedGoal : await loadGoal(),
        ),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(dio, auth, ref.watch(apiUserIdProvider)),
        ),
        accountProfileProvider.overrideWith(
          (ref) async =>
              ref.watch(authSessionProvider).asData?.value.account == null
              ? null
              : const AccountProfile(
                  id: 'synthetic-profile',
                  displayName: 'An Nguyễn',
                  email: 'an@example.test',
                  roles: ['learner'],
                ),
        ),
      ],
    );
    addTearDown(() async {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      container.dispose();
      dio.close();
      await auth.dispose();
    });
    container.read(routerProvider).go('/profile');
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: MediaQueryData(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: RepaintBoundary(key: captureKey, child: const IterPrepApp()),
        ),
      ),
    );
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
    return (container, preferences);
  }

  for (final dark in [false, true]) {
    for (final size in [
      const Size(390, 844),
      const Size(375, 812),
      const Size(320, 740),
      const Size(844, 390),
      const Size(768, 1024),
    ]) {
      testWidgets('profile layout $size dark=$dark', (t) async {
        await mount(
          t,
          dark: dark,
          size: size,
          scale: size.width == 390 ? 1 : 2,
        );
        expect(find.text('An Nguyễn'), findsOneWidget);
        expect(find.text('an@example.test'), findsOneWidget);
        expect(find.text('Mục tiêu của tôi'), findsOneWidget);
        expect(find.text('Backend Developer'), findsOneWidget);
        expect(find.text('Fresher'), findsOneWidget);
        expect(find.text('Python'), findsOneWidget);
        expect(find.text('Lịch sử học tập'), findsOneWidget);
        expect(find.byType(CupertinoNavigationBar), findsNothing);
        expect(
          MediaQuery.textScalerOf(t.element(find.text('An Nguyễn'))).scale(10),
          size.width == 390 ? 10 : 20,
        );
        expect(t.takeException(), isNull);
        if (size.width == 390 &&
            const bool.fromEnvironment('CAPTURE_PROFILE')) {
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(captureKey),
          );
          final output = File(
            '../output/research/profile-polish/after-${dark ? 'dark' : 'light'}.png',
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await output.parent.create(recursive: true);
            await output.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      });
    }
  }

  testWidgets('appearance persists and existing account navigation works', (
    t,
  ) async {
    final (container, preferences) = await mount(t);
    await t.ensureVisible(find.byType(CupertinoSwitch));
    await t.tap(find.byType(CupertinoSwitch));
    await t.pumpAndSettle();
    expect(preferences.getBool('dark'), isTrue);
    await t.ensureVisible(find.byKey(const ValueKey('profile-account')));
    await t.tap(find.byKey(const ValueKey('profile-account')));
    await t.pumpAndSettle();
    expect(container.read(routerProvider).canPop(), isTrue);
    expect(find.text('Tên hiển thị'), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('guest has sign-in entry and no sign-out action', (t) async {
    var goalReads = 0;
    final (container, _) = await mount(
      t,
      guest: true,
      loadGoal: () async {
        goalReads++;
        return selectedGoal;
      },
    );
    expect(goalReads, 0);
    expect(find.text('Đăng xuất'), findsNothing);
    expect(find.text('Đăng nhập để lưu hành trình học'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('profile-account')));
    await t.pumpAndSettle();
    expect(container.read(routerProvider).canPop(), isTrue);
    expect(find.text('Đăng nhập với Google'), findsOneWidget);
  });

  testWidgets('current goal opens existing goal history', (t) async {
    final (container, _) = await mount(t);
    await t.tap(find.byKey(const ValueKey('profile-goal')));
    await t.pumpAndSettle();
    expect(container.read(routerProvider).canPop(), isTrue);
    expect(find.byType(GoalHistoryScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('goal is not treated as empty while loading or after failure', (
    t,
  ) async {
    final pending = Completer<CareerGoal?>();
    var attempts = 0;
    await mount(
      t,
      settle: false,
      loadGoal: () {
        attempts++;
        return attempts == 1 ? pending.future : Future.value(selectedGoal);
      },
    );
    await t.pump();
    expect(find.text('Đang tải mục tiêu…'), findsOneWidget);
    expect(find.text('Chọn mục tiêu'), findsNothing);
    pending.completeError(StateError('synthetic connection failure'));
    await t.pumpAndSettle();
    expect(find.text('Chưa tải được mục tiêu'), findsOneWidget);
    expect(find.text('Chọn mục tiêu'), findsNothing);
    await t.tap(find.byKey(const ValueKey('profile-goal')));
    await t.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Backend Developer'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'a confirmed empty goal offers onboarding and footer stays reachable',
    (t) async {
      final (container, _) = await mount(t, loadGoal: () async => null);
      expect(find.text('Chọn mục tiêu'), findsOneWidget);
      await t.ensureVisible(find.text('Phiên bản 0.1.0'));
      await t.pumpAndSettle();
      expect(
        t.getRect(find.text('Phiên bản 0.1.0')).bottom,
        lessThanOrEqualTo(
          t.getTopLeft(find.byKey(const ValueKey('main-glass-tabs'))).dy,
        ),
      );
      await t.ensureVisible(find.byKey(const ValueKey('profile-goal')));
      await t.tap(find.byKey(const ValueKey('profile-goal')));
      await t.pumpAndSettle();
      expect(container.read(routerProvider).canPop(), isTrue);
      expect(find.byType(CareerOnboardingScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}

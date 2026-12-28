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
import 'package:iterprep/features/competency/presentation/competency_screen.dart';
import 'package:iterprep/features/history/presentation/history_screen.dart';
import 'package:iterprep/features/profile/presentation/account_screen.dart';
import 'package:iterprep/features/profile/presentation/profile_help_screen.dart';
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
    String route = '/profile',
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
    container.read(routerProvider).go(route);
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
    await t.pumpAndSettle();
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
        expect(find.text('Mục tiêu của tôi'), findsNothing);
        expect(find.text('Backend Developer'), findsNothing);
        expect(find.text('Hồ sơ năng lực'), findsOneWidget);
        expect(find.text('Lịch sử đánh giá'), findsOneWidget);
        expect(find.text('Trung tâm trợ giúp'), findsOneWidget);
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
            '../output/research/profile-actions/profile-${dark ? 'dark' : 'light'}.png',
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
    await t.pumpAndSettle();
    await t.tap(find.byType(CupertinoSwitch));
    await t.pumpAndSettle();
    expect(preferences.getBool('dark'), isTrue);
    await t.ensureVisible(find.byKey(const ValueKey('profile-account')));
    await t.pumpAndSettle();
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

  testWidgets('profile menu does not load goals', (t) async {
    var reads = 0;
    await mount(
      t,
      loadGoal: () async {
        reads++;
        throw StateError('goal endpoint unavailable');
      },
    );
    expect(reads, 0);
    expect(find.text('Mục tiêu của tôi'), findsNothing);
    expect(find.text('Hồ sơ năng lực'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final (label, screen) in [
    ('Hồ sơ năng lực', CompetencyScreen),
    ('Lịch sử đánh giá', HistoryScreen),
    ('Thông tin cá nhân', AccountScreen),
    ('Trung tâm trợ giúp', ProfileHelpScreen),
  ]) {
    testWidgets('profile opens $label through existing route guards', (
      t,
    ) async {
      final (container, _) = await mount(t);
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(container.read(routerProvider).canPop(), isTrue);
      expect(find.byType(screen), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('profile footer remains above tabs after scrolling', (t) async {
    await mount(t);
    await t.ensureVisible(find.text('Phiên bản 0.1.0'));
    await t.pumpAndSettle();
    expect(
      t.getRect(find.text('Phiên bản 0.1.0')).bottom,
      lessThanOrEqualTo(
        t.getTopLeft(find.byKey(const ValueKey('main-glass-tabs'))).dy,
      ),
    );
  });

  testWidgets('about shows app information and current version', (t) async {
    await mount(t);
    await t.ensureVisible(find.text('Về IterPrep'));
    await t.pumpAndSettle();
    await t.tap(find.text('Về IterPrep'));
    await t.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    expect(
      find.textContaining('Ứng dụng hỗ trợ chuẩn bị phỏng vấn IT'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('canceling sign-out keeps the account on profile', (t) async {
    final (container, _) = await mount(t);
    await t.ensureVisible(find.text('Đăng xuất'));
    await t.pumpAndSettle();
    await t.tap(find.text('Đăng xuất'));
    await t.pumpAndSettle();
    expect(find.text('Bạn có muốn đăng xuất khỏi IterPrep?'), findsOneWidget);
    expect(container.read(authRepositoryProvider).current.account, isNotNull);
    await t.tap(find.text('Hủy'));
    await t.pumpAndSettle();
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(container.read(authRepositoryProvider).current.account, isNotNull);
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/profile',
    );
  });

  testWidgets(
    'confirmed sign-out clears session and replaces profile with login',
    (t) async {
      final (container, _) = await mount(t);
      await t.ensureVisible(find.text('Đăng xuất'));
      await t.pumpAndSettle();
      await t.tap(find.text('Đăng xuất'));
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('Đăng xuất'),
        ),
      );
      await t.pumpAndSettle();
      expect(container.read(authRepositoryProvider).current.account, isNull);
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/login',
      );
      expect(container.read(routerProvider).canPop(), isFalse);
      expect(find.text('Đăng nhập với Google'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('failed sign-out stays on profile with the account intact', (
    t,
  ) async {
    final (container, _) = await mount(t);
    final auth = container.read(authRepositoryProvider) as FakeAuthRepository;
    auth.failure = const AuthFailure('Chưa thể đăng xuất. Bạn thử lại nhé.');
    await t.ensureVisible(find.text('Đăng xuất'));
    await t.pumpAndSettle();
    await t.tap(find.text('Đăng xuất'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(CupertinoAlertDialog),
        matching: find.text('Đăng xuất'),
      ),
    );
    await t.pumpAndSettle();
    expect(auth.current.account, isNotNull);
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/profile',
    );
    expect(find.text('Chưa thể đăng xuất. Bạn thử lại nhé.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('help search expands relevant answers and clears empty search', (
    t,
  ) async {
    await mount(t, route: '/profile/help');
    final search = find.byType(CupertinoSearchTextField);
    await t.enterText(search, 'thăm dò');
    await t.pumpAndSettle();
    expect(find.text('Bắt đầu đánh giá như thế nào?'), findsNothing);
    await t.tap(find.text('Đánh giá thăm dò có ý nghĩa gì?'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('chưa phải kết quả năng lực chính thức'),
      findsOneWidget,
    );
    await t.enterText(search, 'zzzz');
    await t.pumpAndSettle();
    expect(find.text('Chưa tìm thấy hướng dẫn phù hợp.'), findsOneWidget);
    await t.tap(find.text('Xóa tìm kiếm'));
    await t.pumpAndSettle();
    expect(find.text('Bắt đầu đánh giá như thế nào?'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('help answer opens the existing account editor', (t) async {
    await mount(t, route: '/profile/help');
    await t.enterText(find.byType(CupertinoSearchTextField), 'đổi tên');
    await t.pumpAndSettle();
    await t.tap(find.text('Làm sao đổi tên hiển thị?'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Mở thông tin cá nhân'));
    await t.tap(find.text('Mở thông tin cá nhân'));
    await t.pumpAndSettle();
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('help handles large text and keyboard dark=$dark', (t) async {
      await mount(
        t,
        route: '/profile/help',
        dark: dark,
        size: const Size(375, 812),
        scale: 2,
      );
      final search = find.byType(CupertinoSearchTextField);
      await t.enterText(search, 'kết nối');
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(find.text('Khi mất kết nối thì nên làm gì?'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}

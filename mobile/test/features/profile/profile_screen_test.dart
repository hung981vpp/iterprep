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
import 'package:iterprep/features/profile/domain/account_profile.dart';
import 'package:iterprep/features/profile/profile_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';

const captureKey = ValueKey('profile-capture');

void main() {
  setUpAll(() async {
    await (FontLoader('BeVietnamPro')
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf')))
        .load();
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
    await t.pumpAndSettle();
    return (container, preferences);
  }

  for (final dark in [false, true]) {
    for (final size in [
      const Size(390, 844),
      const Size(320, 740),
      const Size(844, 390),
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
            '../output/research/profile-refresh/profile-${dark ? 'dark' : 'light'}.png',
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
    await t.tap(find.byType(CupertinoSwitch));
    await t.pumpAndSettle();
    expect(preferences.getBool('dark'), isTrue);
    await t.tap(find.byKey(const ValueKey('profile-account')));
    await t.pumpAndSettle();
    expect(container.read(routerProvider).canPop(), isTrue);
    expect(find.text('Tên hiển thị'), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('guest has sign-in entry and no sign-out action', (t) async {
    final (container, _) = await mount(t, guest: true);
    expect(find.text('Đăng xuất'), findsNothing);
    expect(find.text('Đăng nhập để lưu hành trình học'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('profile-account')));
    await t.pumpAndSettle();
    expect(container.read(routerProvider).canPop(), isTrue);
    expect(find.text('Đăng nhập với Google'), findsOneWidget);
  });
}

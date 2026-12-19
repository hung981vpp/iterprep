import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/features/home/presentation/home_screen.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/features/career/career.dart';

Future<ProviderContainer> mountApp(
  WidgetTester tester, {
  bool dark = false,
}) async {
  SharedPreferences.setMockInitialValues({'dark': dark});
  final preferences = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [preferencesProvider.overrideWithValue(preferences)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const IterPrepApp()),
  );
  container.read(routerProvider).go('/home');
  await tester.pumpAndSettle();
  return container;
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'Glass tabs switch routes and retain scroll state (dark=$dark)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mountApp(tester, dark: dark);
        final tabs = find.byType(GlassTabBar);
        expect(tabs, findsOneWidget);
        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scroll.position.jumpTo(120);
        await tester.pumpAndSettle();
        final offset = scroll.position.pixels;
        final labels = [
          'Đánh giá',
          'Ôn tập',
          'AI Agent',
          'Cá nhân',
          'Trang chủ',
        ];
        final paths = ['/assessment', '/learning', '/ai', '/profile', '/home'];
        for (var i = 0; i < labels.length; i++) {
          final label = find
              .descendant(of: tabs, matching: find.text(labels[i]))
              .first;
          await tester.tap(label);
          await tester.pumpAndSettle();
          expect(
            container
                .read(routerProvider)
                .routeInformationProvider
                .value
                .uri
                .path,
            paths[i],
          );
          expect(tester.takeException(), isNull);
        }
        expect(scroll.position.pixels, offset);
        expect(tester.widget<GlassTabBar>(tabs).selectedIndex, 0);
      },
    );
  }

  testWidgets(
    'Unsigned users cannot save preview goals and assessment remains unavailable',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mountApp(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      await Scrollable.ensureVisible(
        tester.element(find.text('Chọn mục tiêu nghề nghiệp')),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn mục tiêu nghề nghiệp'));
      await tester.pumpAndSettle();
      expect(find.text('Lưu mục tiêu'), findsNothing);
      expect(
        find.text('Chưa tải được danh sách vị trí. Bạn thử lại nhé.'),
        findsOneWidget,
      );
      expect(container.read(goalProvider), isNull);
      expect(container.read(preferencesProvider).getString('goal.v1'), isNull);
      container.read(routerProvider).go('/assessment');
      await tester.pumpAndSettle();
      expect(find.text('Chọn mục tiêu'), findsOneWidget);
      expect(find.text('Đánh giá chưa mở'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [
    const Size(375, 812),
    const Size(844, 390),
    const Size(768, 1024),
  ]) {
    testWidgets('Routes support dark mode and large text at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final container = await mountApp(tester, dark: true);
      expect(tester.takeException(), isNull);
      for (final route in [
        '/assessment',
        '/learning',
        '/ai',
        '/profile',
        '/goal',
        '/goal/history',
        '/profile/account',
        '/competency',
        '/history',
        '/login',
        '/auth/callback',
        '/unknown',
      ]) {
        container.read(routerProvider).go(route);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: route);
      }
    });
  }
}

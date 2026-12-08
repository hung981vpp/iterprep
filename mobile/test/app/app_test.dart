import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracnghiem247/app/app.dart';
import 'package:tracnghiem247/app/router.dart';
import 'package:tracnghiem247/core/storage/preferences_provider.dart';
import 'package:tracnghiem247/features/career/career.dart';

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
    UncontrolledProviderScope(
      container: container,
      child: const TracNghiemApp(),
    ),
  );
  container.read(routerProvider).go('/home');
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('Goal selection persists and assessment remains unavailable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mountApp(tester);
    expect(find.text('TRẮC NGHIỆM 247'), findsOneWidget);
    await tester.tap(find.text('Chọn mục tiêu nghề nghiệp'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lưu mục tiêu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu mục tiêu'));
    await tester.pumpAndSettle();
    expect(container.read(goalProvider)?.role, 'Backend Developer');
    expect(container.read(preferencesProvider).getString('goal.v1'), isNotNull);
    container.read(routerProvider).go('/assessment');
    await tester.pumpAndSettle();
    expect(find.text('Đánh giá chưa mở'), findsOneWidget);
    final button = tester.widget<CupertinoButton>(
      find.ancestor(
        of: find.text('Đánh giá chưa mở'),
        matching: find.byType(CupertinoButton),
      ),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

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

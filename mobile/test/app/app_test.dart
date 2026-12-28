import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:iterprep/features/assistant/presentation/assistant_composer.dart';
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
  for (final config in [
    (size: const Size(393, 851), ratio: 2.75, scale: 1.0, keyboard: 300.0),
    (size: const Size(390, 844), ratio: 1.0, scale: 2.0, keyboard: 320.0),
    (size: const Size(844, 390), ratio: 1.0, scale: 2.0, keyboard: 180.0),
  ]) {
    testWidgets('assistant composer follows keyboard in real shell $config', (
      tester,
    ) async {
      tester.view.physicalSize = config.size * config.ratio;
      tester.view.devicePixelRatio = config.ratio;
      tester.platformDispatcher.textScaleFactorTestValue = config.scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = await mountApp(tester);
      container.read(routerProvider).go('/ai');
      await tester.pumpAndSettle();
      final field = find.byType(CupertinoTextField);
      const draft = 'Tôi có thể tạm dừng và tiếp tục bài đánh giá như thế nào?';
      await tester.enterText(field, draft);
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      final focus = tester
          .widget<AssistantComposer>(find.byType(AssistantComposer))
          .focusNode;
      expect(focus.hasFocus, isTrue);
      for (final keyboard in [config.keyboard, config.keyboard + 20, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(
          bottom: keyboard * config.ratio,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.state<EditableTextState>(find.byType(EditableText)),
          same(editable),
          reason: 'Opening IME must not recreate the text input',
        );
        expect(
          focus.hasFocus,
          isTrue,
          reason: 'Changing IME height must preserve input focus',
        );
        if (keyboard > 0) expect(tester.testTextInput.isVisible, isTrue);
        expect(
          tester
              .widget<AssistantComposer>(find.byType(AssistantComposer))
              .controller
              .text,
          draft,
        );
        if (keyboard > 0) {
          expect(find.byKey(const ValueKey('main-glass-tabs')), findsNothing);
          expect(
            find.byKey(const ValueKey('main-accessible-tabs')),
            findsNothing,
          );
          final rect = tester.getRect(find.byType(AssistantComposer));
          final keyboardTop = config.size.height - keyboard;
          expect(keyboardTop - rect.bottom, inInclusiveRange(0, 20));
          expect(rect.top, greaterThanOrEqualTo(0));
        } else {
          expect(
            find.byKey(
              ValueKey(
                config.scale > 1 ? 'main-accessible-tabs' : 'main-glass-tabs',
              ),
            ),
            findsOneWidget,
          );
        }
      }
      // A touch inside the editor keeps IME open; a background touch closes it.
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      tester.view.viewInsets = FakeViewPadding(
        bottom: config.keyboard * config.ratio,
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(4, 40));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(
        tester
            .widget<AssistantComposer>(find.byType(AssistantComposer))
            .controller
            .text,
        draft,
      );
      expect(
        tester.state<EditableTextState>(find.byType(EditableText)),
        same(editable),
      );
      container.read(routerProvider).go('/profile');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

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

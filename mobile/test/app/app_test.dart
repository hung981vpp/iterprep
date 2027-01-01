import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/features/assistant/presentation/assistant_composer.dart';
import 'package:iterprep/features/assistant/assistant_providers.dart';
import 'package:iterprep/features/assistant/domain/assistant_repository.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/features/home/presentation/home_screen.dart';
import 'package:iterprep/features/home/presentation/widgets/home_header.dart';
import 'package:iterprep/shared/widgets/app_navigation_bar.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/career/career.dart';

class HistoryAssistant extends AssistantController {
  HistoryAssistant(this.history);
  final List<ChatMessage> history;
  @override
  AssistantState build() => AssistantState(messages: history);
}

Future<ProviderContainer> mountApp(
  WidgetTester tester, {
  bool dark = false,
  List<ChatMessage> chatHistory = const [],
}) async {
  SharedPreferences.setMockInitialValues({'dark': dark});
  final preferences = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      preferencesProvider.overrideWithValue(preferences),
      if (chatHistory.isNotEmpty)
        assistantControllerProvider.overrideWith(
          () => HistoryAssistant(chatHistory),
        ),
    ],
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
  for (final textScale in [1.0, 2.0]) {
    testWidgets(
      'opening keyboard preserves transcript position scale=$textScale',
      (tester) async {
        tester.view.physicalSize = const Size(393, 851) * 2.75;
        tester.view.devicePixelRatio = 2.75;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        const safePadding = FakeViewPadding(top: 66, bottom: 66);
        tester.view.viewPadding = safePadding;
        tester.view.padding = safePadding;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = await mountApp(
          tester,
          chatHistory: [
            for (var i = 0; i < 2; i++)
              ChatMessage(
                'history-$i',
                i.isEven ? 'user' : 'assistant',
                List.filled(
                  i.isEven ? 1 : 40,
                  'Synthetic chat history $i.\n',
                ).join(),
              ),
          ],
        );
        container.read(routerProvider).go('/ai');
        await tester.pumpAndSettle();
        final controller = tester
            .widget<AiConversationView>(find.byType(AiConversationView))
            .scrollController!;
        for (final fraction in [0.0, 0.5, 1.0]) {
          controller.jumpTo(controller.position.maxScrollExtent * fraction);
          await tester.pumpAndSettle();
          final offset = controller.offset;
          final transcriptTop = tester
              .getTopLeft(find.byType(AiConversationView))
              .dy;
          await tester.tap(find.byType(CupertinoTextField));
          await tester.pump();
          for (final keyboard in [50.0, 140.0, 280.0, 320.0]) {
            tester.view.padding = const FakeViewPadding(top: 66);
            tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2.75);
            await tester.pump(const Duration(milliseconds: 50));
            await tester.pump(const Duration(milliseconds: 200));
            expect(
              controller.offset,
              closeTo(offset, 1),
              reason: 'fraction=$fraction keyboard=$keyboard',
            );
            expect(
              tester.getTopLeft(find.byType(AiConversationView)).dy,
              transcriptTop,
            );
          }
          tester
              .widget<AssistantComposer>(find.byType(AssistantComposer))
              .focusNode
              .unfocus();
          tester.view.viewInsets = const FakeViewPadding();
          tester.view.padding = safePadding;
          await tester.pumpAndSettle();
          expect(controller.offset, closeTo(offset, 1));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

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
          expect(find.byKey(const ValueKey('main-flat-tabs')), findsNothing);
          final rect = tester.getRect(find.byType(AssistantComposer));
          final keyboardTop = config.size.height - keyboard;
          expect(keyboardTop - rect.bottom, inInclusiveRange(0, 20));
          expect(rect.top, greaterThanOrEqualTo(0));
        } else {
          expect(find.byKey(const ValueKey('main-flat-tabs')), findsOneWidget);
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
      'Flat tabs switch routes and retain scroll state (dark=$dark)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mountApp(tester, dark: dark);
        final tabs = find.byKey(const ValueKey('main-flat-tabs'));
        expect(tabs, findsOneWidget);
        final tabBounds = tester.getRect(tabs);
        expect(tabBounds.left, 0);
        expect(tabBounds.right, 390);
        expect(tabBounds.bottom, 844);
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
          if (paths[i] == '/home') {
            expect(find.byType(HomeNavigationBar), findsOneWidget);
            expect(tester.getTopLeft(find.byType(HomeNavigationBar)).dy, 0);
          } else {
            final header = find.byType(AppNavigationBar);
            expect(header, findsOneWidget);
            final title = switch (paths[i]) {
              '/ai' => 'Trợ lý AI',
              _ => labels[i],
            };
            expect(
              find.descendant(of: header, matching: find.text(title)),
              findsOneWidget,
            );
          }
          final selectedIndex = (i + 1) % 5;
          final selectedTab = find.byKey(ValueKey('main-tab-$selectedIndex'));
          expect(
            tester.widget<Semantics>(selectedTab).properties.selected,
            isTrue,
          );
          expect(tester.getSize(selectedTab).height, greaterThanOrEqualTo(48));
          final selectedLabel = tester.widget<Text>(
            find.descendant(of: selectedTab, matching: find.text(labels[i])),
          );
          expect(selectedLabel.style?.fontWeight, FontWeight.w700);
          expect(
            selectedLabel.style?.color,
            AppColors.resolve(tester.element(tabs), AppColors.primary),
          );
        }
        expect(scroll.position.pixels, offset);
        expect(
          tester
              .widget<Semantics>(find.byKey(const ValueKey('main-tab-0')))
              .properties
              .selected,
          isTrue,
        );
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

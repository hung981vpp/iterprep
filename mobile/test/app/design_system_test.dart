import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/shared/widgets/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _channel(int v) {
  final s = v / 255;
  return s <= .03928 ? s / 12.92 : math.pow((s + .055) / 1.055, 2.4).toDouble();
}

double luminance(Color c) =>
    .2126 * _channel((c.r * 255).round()) +
    .7152 * _channel((c.g * 255).round()) +
    .0722 * _channel((c.b * 255).round());

double contrast(Color a, Color b) {
  final l1 = luminance(a), l2 = luminance(b);
  return (math.max(l1, l2) + .05) / (math.min(l1, l2) + .05);
}

Color pick(Color c, bool dark) =>
    c is CupertinoDynamicColor ? (dark ? c.darkColor : c.color) : c;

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

const captureKey = ValueKey('ds-capture');

Widget host(
  Widget child, {
  bool dark = false,
  double scale = 1,
  bool reduceMotion = false,
}) => CupertinoApp(
  debugShowCheckedModeBanner: false,
  theme: appTheme(dark ? Brightness.dark : Brightness.light),
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      disableAnimations: reduceMotion,
    ),
    child: RepaintBoundary(key: captureKey, child: app!),
  ),
  home: CupertinoPageScaffold(
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: child,
      ),
    ),
  ),
);

Widget gallery() => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    const PreviewLabel(),
    const SizedBox(height: 16),
    const Kicker('Bộ thành phần'),
    Builder(
      builder: (c) =>
          Text('Thiết kế Warm Editorial', style: heading(26, context: c)),
    ),
    const SizedBox(height: 16),
    const Notice('Thông tin trung tính cho người học.'),
    const SizedBox(height: 8),
    const Notice('Đã lưu thành công.', tone: NoticeTone.success),
    const SizedBox(height: 8),
    const Notice('Cần kiểm tra lại dữ liệu.', tone: NoticeTone.warning),
    const SizedBox(height: 8),
    const Notice('Không tải được dữ liệu.', tone: NoticeTone.error),
    const SizedBox(height: 16),
    const Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        StatusBadge('Chưa đủ bằng chứng'),
        StatusBadge('Đang học', tone: StatusTone.accent),
        StatusBadge('Đang chờ xử lý', tone: StatusTone.info),
        StatusBadge('Đạt mục tiêu', tone: StatusTone.success),
        StatusBadge('Cần củng cố', tone: StatusTone.warning),
        StatusBadge('Chưa thể tạo', tone: StatusTone.error),
      ],
    ),
    const SizedBox(height: 16),
    const CodePanel('SELECT name\nFROM skills\nWHERE active = true;'),
    const SizedBox(height: 16),
    ChoiceCard(label: 'Phương án đã chọn', selected: true, onTap: () {}),
    ChoiceCard(label: 'Phương án chưa chọn', selected: false, onTap: () {}),
    const ChoiceCard(label: 'Phương án bị khóa', selected: false),
    const SizedBox(height: 8),
    ActionButton('Hành động chính', onPressed: () {}),
    const SizedBox(height: 8),
    ActionButton('Hành động phụ', secondary: true, onPressed: () {}),
    const SizedBox(height: 8),
    const ActionButton('Đang bị khóa'),
    const SizedBox(height: 8),
    const ActionButton('Đang xử lý', busy: true),
    const SizedBox(height: 16),
    Builder(
      builder: (c) => CupertinoTextField(
        placeholder: 'Ô nhập đang bật',
        decoration: appFieldDecoration(c),
        style: AppTypography.body(c),
      ),
    ),
    const SizedBox(height: 8),
    Builder(
      builder: (c) => CupertinoTextField(
        placeholder: 'Ô nhập bị khóa',
        enabled: false,
        decoration: appFieldDecoration(c, enabled: false),
        style: AppTypography.body(c),
      ),
    ),
  ],
);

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

void main() {
  setUpAll(loadFonts);

  group('contrast', () {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      void expectRatio(Color fg, Color bg, double min, String label) {
        final ratio = contrast(pick(fg, dark), pick(bg, dark));
        expect(
          ratio,
          greaterThanOrEqualTo(min),
          reason: '$label $mode ${ratio.toStringAsFixed(2)}',
        );
      }

      test('foreground tokens read on every surface ($mode)', () {
        for (final bg in [
          AppColors.background,
          AppColors.paper,
          AppColors.surface,
          AppColors.tint,
        ]) {
          for (final fg in [
            AppColors.headingInk,
            AppColors.ink,
            AppColors.muted,
            AppColors.kickerInk,
            AppColors.primary,
          ]) {
            expectRatio(fg, bg, 4.5, 'text on surface');
          }
        }
        expectRatio(AppColors.codeInk, AppColors.codeSurface, 4.5, 'code');
        expectRatio(AppColors.ink, AppColors.inputSurface, 4.5, 'input');
      });

      test('interactive and brand pairs meet AA ($mode)', () {
        expectRatio(
          AppColors.onInteractivePrimary,
          AppColors.interactivePrimary,
          4.5,
          'primary button',
        );
        expectRatio(
          AppColors.onInteractiveSecondary,
          AppColors.interactiveSecondary,
          4.5,
          'secondary button',
        );
        expectRatio(AppColors.onPrimary, AppColors.primary, 4.5, 'accent');
        expectRatio(
          AppColors.tabSelected,
          AppColors.surface,
          4.5,
          'tab selected',
        );
        expectRatio(
          AppColors.tabUnselected,
          AppColors.surface,
          4.5,
          'tab unselected',
        );
        expectRatio(
          AppColors.ink,
          AppColors.choiceSelectedFill,
          4.5,
          'selected choice',
        );
        expectRatio(
          AppColors.brandCream,
          AppColors.brandNavySurface,
          4.5,
          'hero text',
        );
        expectRatio(
          AppColors.onBrandNavyMuted,
          AppColors.brandNavySurface,
          4.5,
          'hero muted',
        );
        expectRatio(
          AppColors.choiceSelectedBorder,
          AppColors.surface,
          3,
          'selection border',
        );
        expectRatio(
          AppColors.disabledInk,
          AppColors.disabledFill,
          3,
          'disabled text',
        );
      });

      test('semantic feedback reads on its own surface ($mode)', () {
        expectRatio(AppColors.info, AppColors.infoSurface, 4.5, 'info');
        expectRatio(
          AppColors.success,
          AppColors.successSurface,
          4.5,
          'success',
        );
        expectRatio(
          AppColors.warning,
          AppColors.warningSurface,
          4.5,
          'warning',
        );
        expectRatio(AppColors.error, AppColors.errorSurface, 4.5, 'error');
      });
    }

    test('brand navy never inverts and disabled differs from enabled', () {
      for (final dark in [false, true]) {
        expect(luminance(pick(AppColors.brandNavy, dark)), lessThan(.05));
        expect(
          luminance(pick(AppColors.brandNavySurface, dark)),
          lessThan(.05),
        );
        expect(
          pick(AppColors.disabledFill, dark),
          isNot(pick(AppColors.interactivePrimary, dark)),
        );
        expect(
          pick(AppColors.disabledFill, dark),
          isNot(pick(AppColors.interactiveSecondary, dark)),
        );
      }
    });
  });

  group('components', () {
    testWidgets('StatusBadge keeps the supplied casing for every tone', (
      t,
    ) async {
      await t.pumpWidget(
        host(
          Column(
            children: [
              for (final tone in StatusTone.values)
                StatusBadge('Đạt mục tiêu ${tone.name}', tone: tone),
            ],
          ),
        ),
      );
      for (final tone in StatusTone.values) {
        expect(find.text('Đạt mục tiêu ${tone.name}'), findsOneWidget);
      }
    });

    testWidgets('CodePanel renders the exact code text', (t) async {
      await t.pumpWidget(host(const CodePanel('print("a")')));
      expect(find.text('print("a")'), findsOneWidget);
    });

    testWidgets('ChoiceCard states, taps and reduced motion', (t) async {
      var taps = 0;
      await t.pumpWidget(
        host(
          Column(
            children: [
              ChoiceCard(label: 'A', selected: true, onTap: () => taps++),
              const ChoiceCard(label: 'B', selected: false),
            ],
          ),
          reduceMotion: true,
        ),
      );
      final cards = t.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      expect(cards.every((c) => c.duration == Duration.zero), isTrue);
      await t.tap(find.text('A'));
      await t.tap(find.text('B'));
      expect(taps, 1);
      final semantics = t.getSemantics(find.text('A'));
      expect(semantics.flagsCollection.isSelected, isNotNull);
      expect(t.takeException(), isNull);
    });

    testWidgets('ChoiceCard animates when motion is allowed', (t) async {
      await t.pumpWidget(host(const ChoiceCard(label: 'A', selected: false)));
      expect(
        t.widget<AnimatedContainer>(find.byType(AnimatedContainer)).duration,
        AppMotion.fast,
      );
    });

    testWidgets('ActionButton enabled, disabled and busy states', (t) async {
      var taps = 0;
      await t.pumpWidget(
        host(
          Column(
            children: [
              ActionButton('Bật', onPressed: () => taps++),
              const ActionButton('Khóa'),
              const ActionButton('Chờ', busy: true),
            ],
          ),
        ),
      );
      CupertinoButton button(String text) =>
          t.widget<CupertinoButton>(find.widgetWithText(CupertinoButton, text));
      expect(button('Bật').onPressed, isNotNull);
      expect(button('Khóa').onPressed, isNull);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      await t.tap(find.text('Bật'));
      await t.tap(find.text('Khóa'));
      expect(taps, 1);
    });

    testWidgets('Notice renders every tone', (t) async {
      await t.pumpWidget(
        host(
          Column(
            children: [
              for (final tone in NoticeTone.values)
                Notice('Thông báo ${tone.name}', tone: tone),
            ],
          ),
        ),
      );
      for (final tone in NoticeTone.values) {
        expect(find.text('Thông báo ${tone.name}'), findsOneWidget);
      }
    });

    for (final size in [
      const Size(320, 740),
      const Size(390, 844),
      const Size(844, 390),
    ]) {
      for (final dark in [false, true]) {
        testWidgets('gallery survives 2x text at $size dark=$dark', (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          await t.pumpWidget(host(gallery(), dark: dark, scale: 2));
          await t.pump(const Duration(milliseconds: 300));
          expect(t.takeException(), isNull);
        });
      }
    }
  });

  group('screenshots', () {
    for (final dark in [false, true]) {
      testWidgets('components dark=$dark', (t) async {
        t.view.physicalSize = const Size(390, 1900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(host(gallery(), dark: dark));
        await t.pump(const Duration(milliseconds: 300));
        await capture(t, 'mobile-components-${dark ? "dark" : "light"}');
      });
      for (final route in ['/home', '/profile']) {
        testWidgets('app $route dark=$dark', (t) async {
          t.view.physicalSize = const Size(390, 844);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          SharedPreferences.setMockInitialValues({'dark': dark});
          final preferences = await SharedPreferences.getInstance();
          final container = ProviderContainer(
            overrides: [preferencesProvider.overrideWithValue(preferences)],
          );
          addTearDown(container.dispose);
          await t.pumpWidget(
            RepaintBoundary(
              key: captureKey,
              child: UncontrolledProviderScope(
                container: container,
                child: const IterPrepApp(),
              ),
            ),
          );
          container.read(routerProvider).go(route);
          await t.pumpAndSettle();
          await capture(
            t,
            'mobile-${route.substring(1)}-${dark ? "dark" : "light"}',
          );
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpAndSettle();
        });
      }
    }
  });
}

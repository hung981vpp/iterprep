import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoDynamicColor;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/core/theme/admin_theme.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:iterprep_admin/shared/widgets/admin_list_page.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart' hide Adapter;

import '../support/fixtures.dart';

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
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await (FontLoader('BeVietnamPro')
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf')))
      .load();
  await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
        rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
      ))
      .load();
}

const captureKey = ValueKey('admin-ds-capture');

Widget host(
  Widget child, {
  bool dark = false,
  double scale = 1,
  bool reduceMotion = false,
}) {
  final brightness = dark ? Brightness.dark : Brightness.light;
  final shadTheme = buildAdminShadTheme(brightness);
  return ShadApp.custom(
    theme: shadTheme,
    darkTheme: shadTheme,
    appBuilder: (context) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildAdminMaterialTheme(brightness),
      builder: (context, app) => ShadAppBuilder(
        child:
            // ignore: deprecated_member_use
            MaterialUiCompatibilityBridge(
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: reduceMotion,
                ),
                child: RepaintBoundary(key: captureKey, child: app!),
              ),
            ),
      ),
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: child,
          ),
        ),
      ),
    ),
  );
}

Widget gallery() => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    const FeedbackPanel('Thông tin trung tính cho quản trị viên.'),
    const FeedbackPanel('Đã lưu thành công.', tone: AdminNoticeTone.success),
    const FeedbackPanel(
      'Cần kiểm tra lại dữ liệu.',
      tone: AdminNoticeTone.warning,
    ),
    const FeedbackPanel('Không tải được dữ liệu.', tone: AdminNoticeTone.error),
    const Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        AdminStatusBadge('Bản nháp'),
        AdminStatusBadge('Đang xem xét', tone: AdminStatusTone.accent),
        AdminStatusBadge('Đang chờ', tone: AdminStatusTone.info),
        AdminStatusBadge('Đã công bố', tone: AdminStatusTone.success),
        AdminStatusBadge('Cần xử lý', tone: AdminStatusTone.warning),
        AdminStatusBadge('Bị chặn', tone: AdminStatusTone.error),
      ],
    ),
    const SizedBox(height: 16),
    const AdminCodeBlock('SELECT name\nFROM skills\nWHERE active = true;'),
    const SizedBox(height: 16),
    AdminChoiceCard(label: 'Phương án đã chọn', selected: true, onTap: () {}),
    AdminChoiceCard(
      label: 'Phương án chưa chọn',
      selected: false,
      onTap: () {},
    ),
    const AdminChoiceCard(label: 'Phương án bị khóa', selected: false),
    const SizedBox(height: 8),
    Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        AdminButton('Hành động chính', onPressed: () {}),
        AdminButton('Hành động phụ', secondary: true, onPressed: () {}),
        const AdminButton('Đang bị khóa'),
        const AdminButton('Đang xử lý', busy: true),
      ],
    ),
    const SizedBox(height: 16),
    LabeledField('Ô nhập đang bật', controller: TextEditingController()),
    LabeledField(
      'Ô nhập bị khóa',
      controller: TextEditingController(),
      enabled: false,
    ),
  ],
);

Future<void> capture(WidgetTester tester, Key key, String name) async {
  if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] != '1') return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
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
          AdminColors.background,
          AdminColors.sidebar,
          AdminColors.paper,
          AdminColors.tint,
        ]) {
          for (final fg in [
            AdminColors.headingInk,
            AdminColors.ink,
            AdminColors.muted,
            AdminColors.kickerInk,
            AdminColors.primary,
          ]) {
            expectRatio(fg, bg, 4.5, 'text on surface');
          }
        }
        expectRatio(AdminColors.codeInk, AdminColors.codeSurface, 4.5, 'code');
        expectRatio(AdminColors.ink, AdminColors.inputSurface, 4.5, 'input');
      });

      test('interactive and brand pairs meet AA ($mode)', () {
        expectRatio(
          AdminColors.onInteractivePrimary,
          AdminColors.interactivePrimary,
          4.5,
          'primary button',
        );
        expectRatio(
          AdminColors.onInteractiveSecondary,
          AdminColors.interactiveSecondary,
          4.5,
          'secondary button',
        );
        expectRatio(AdminColors.onPrimary, AdminColors.primary, 4.5, 'accent');
        expectRatio(
          AdminColors.tabSelected,
          AdminColors.tabIndicator,
          4.5,
          'active nav',
        );
        expectRatio(
          AdminColors.ink,
          AdminColors.tabIndicator,
          4.5,
          'nav indicator',
        );
        expectRatio(
          AdminColors.tabUnselected,
          AdminColors.sidebar,
          4.5,
          'nav idle',
        );
        expectRatio(
          AdminColors.ink,
          AdminColors.choiceSelectedFill,
          4.5,
          'selected choice',
        );
        expectRatio(
          AdminColors.brandCream,
          AdminColors.brandNavySurface,
          4.5,
          'masthead',
        );
        expectRatio(
          AdminColors.onBrandNavyMuted,
          AdminColors.brandNavySurface,
          4.5,
          'masthead muted',
        );
        expectRatio(
          AdminColors.choiceSelectedBorder,
          AdminColors.paper,
          3,
          'selection border',
        );
        expectRatio(
          AdminColors.disabledInk,
          AdminColors.disabledFill,
          3,
          'disabled text',
        );
      });

      test('semantic feedback reads on its own surface ($mode)', () {
        expectRatio(AdminColors.info, AdminColors.infoSurface, 4.5, 'info');
        expectRatio(
          AdminColors.success,
          AdminColors.successSurface,
          4.5,
          'success',
        );
        expectRatio(
          AdminColors.warning,
          AdminColors.warningSurface,
          4.5,
          'warning',
        );
        expectRatio(AdminColors.error, AdminColors.errorSurface, 4.5, 'error');
      });
    }

    test('brand navy never inverts and disabled differs from enabled', () {
      for (final dark in [false, true]) {
        expect(luminance(pick(AdminColors.brandNavy, dark)), lessThan(.05));
        expect(
          luminance(pick(AdminColors.brandNavySurface, dark)),
          lessThan(.05),
        );
        expect(
          pick(AdminColors.disabledFill, dark),
          isNot(pick(AdminColors.interactivePrimary, dark)),
        );
        expect(
          pick(AdminColors.disabledFill, dark),
          isNot(pick(AdminColors.interactiveSecondary, dark)),
        );
      }
    });
  });

  group('components', () {
    testWidgets('AdminStatusBadge keeps the supplied casing for every tone', (
      t,
    ) async {
      await t.pumpWidget(
        host(
          Column(
            children: [
              for (final tone in AdminStatusTone.values)
                AdminStatusBadge('Đã công bố ${tone.name}', tone: tone),
            ],
          ),
        ),
      );
      for (final tone in AdminStatusTone.values) {
        expect(find.text('Đã công bố ${tone.name}'), findsOneWidget);
      }
    });

    testWidgets('AdminCodeBlock renders the exact code text', (t) async {
      await t.pumpWidget(host(const AdminCodeBlock('print("a")')));
      expect(find.text('print("a")'), findsOneWidget);
    });

    testWidgets('AdminChoiceCard states, taps and reduced motion', (t) async {
      var taps = 0;
      await t.pumpWidget(
        host(
          Column(
            children: [
              AdminChoiceCard(label: 'A', selected: true, onTap: () => taps++),
              const AdminChoiceCard(label: 'B', selected: false),
            ],
          ),
          reduceMotion: true,
        ),
      );
      final cards = t.widgetList<KiteButton>(find.byType(KiteButton)).toList();
      expect(cards, hasLength(2));
      expect(cards.first.variant, KiteButtonVariant.secondary);
      expect(cards.first.enabled, isTrue);
      expect(cards.last.variant, KiteButtonVariant.outline);
      expect(cards.last.enabled, isFalse);
      // Kite choices are static controls, including under reduced motion.
      expect(find.byType(AnimatedContainer), findsNothing);
      await t.tap(find.text('A'));
      await t.tap(find.text('B'), warnIfMissed: false);
      expect(taps, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('AdminChoiceCard uses the original Kite selection variant', (
      t,
    ) async {
      await t.pumpWidget(
        host(const AdminChoiceCard(label: 'A', selected: false)),
      );
      expect(
        t.widget<KiteButton>(find.byType(KiteButton)).variant,
        KiteButtonVariant.outline,
      );
    });

    for (final width in [390.0, 1440.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'Controls are compact on desktop and fit scaled text: $width $scale',
          (t) async {
            t.view.physicalSize = Size(width, 900);
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.resetPhysicalSize);
            addTearDown(t.view.resetDevicePixelRatio);
            final controller = TextEditingController();
            addTearDown(controller.dispose);
            await t.pumpWidget(
              host(
                SizedBox(
                  width: 320,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AdminButton('Lưu thay đổi', onPressed: () {}),
                      KiteInput(
                        controller: controller,
                        placeholder: 'Tìm kiếm…',
                        leading: const Icon(Icons.search, size: 16),
                      ),
                    ],
                  ),
                ),
                scale: scale,
              ),
            );
            await t.pumpAndSettle();
            final button = t.getRect(find.byType(AdminButton));
            final input = t.getRect(find.byType(ShadInput));
            final minimum = width < 640 ? 48.0 : 36.0;
            expect(button.height, greaterThanOrEqualTo(minimum));
            expect(input.height, greaterThanOrEqualTo(minimum));
            if (width >= 640 && scale == 1) {
              expect(button.height, lessThanOrEqualTo(36));
              expect(input.height, lessThanOrEqualTo(40));
            }
            expect(
              t.getRect(find.text('Tìm kiếm…')).center.dy,
              closeTo(input.center.dy, 1),
            );
            await t.enterText(find.byType(ShadInput), 'Python');
            await t.pumpAndSettle();
            final text = t.getRect(find.byType(EditableText));
            final filled = t.getRect(find.byType(ShadInput));
            expect(text.center.dy, closeTo(filled.center.dy, 1));
            expect(text.top, greaterThanOrEqualTo(filled.top));
            expect(text.bottom, lessThanOrEqualTo(filled.bottom));
            expect(t.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('AdminButton enabled, disabled and busy states', (t) async {
      var taps = 0;
      await t.pumpWidget(
        host(
          Column(
            children: [
              AdminButton('Bật', onPressed: () => taps++),
              const AdminButton('Khóa'),
              const AdminButton('Chờ', busy: true),
            ],
          ),
        ),
      );
      ShadButton button(String text) =>
          t.widget<ShadButton>(find.widgetWithText(ShadButton, text));
      expect(button('Bật').onPressed, isNotNull);
      expect(button('Khóa').onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.text('Bật'));
      await t.tap(find.text('Khóa'));
      expect(taps, 1);
    });

    testWidgets('LabeledField honours the disabled state', (t) async {
      await t.pumpWidget(
        host(
          Column(
            children: [
              LabeledField('Bật', controller: TextEditingController()),
              LabeledField(
                'Khóa',
                controller: TextEditingController(),
                enabled: false,
              ),
            ],
          ),
        ),
      );
      final fields = t.widgetList<ShadInput>(find.byType(ShadInput));
      expect(fields.map((f) => f.enabled), [true, false]);
    });

    testWidgets('Action notices use Kite toasts for every tone', (t) async {
      for (final tone in AdminNoticeTone.values) {
        await t.pumpWidget(
          host(AdminToastNotice('Thông báo ${tone.name}', tone: tone)),
        );
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ShadToast),
            matching: find.text('Thông báo ${tone.name}'),
          ),
          findsOneWidget,
        );
        expect(find.byType(KiteAlert), findsNothing);
      }
    });

    testWidgets(
      'Expired action toast stays dismissed through rebuilds but a new message appears',
      (t) async {
        await t.pumpWidget(host(const AdminToastNotice('Đã lưu.')));
        await t.pumpAndSettle();
        expect(find.text('Đã lưu.'), findsOneWidget);
        await t.pump(const Duration(seconds: 6));
        await t.pumpAndSettle();
        expect(find.text('Đã lưu.'), findsNothing);
        await t.pumpWidget(host(const AdminToastNotice('Đã lưu.'), dark: true));
        await t.pumpAndSettle();
        expect(find.text('Đã lưu.'), findsNothing);
        await t.pumpWidget(host(const AdminToastNotice('Thao tác tiếp theo.')));
        await t.pumpAndSettle();
        expect(find.text('Thao tác tiếp theo.'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('FeedbackPanel renders every tone', (t) async {
      await t.pumpWidget(
        host(
          Column(
            children: [
              for (final tone in AdminNoticeTone.values)
                FeedbackPanel('Thông báo ${tone.name}', tone: tone),
            ],
          ),
        ),
      );
      for (final tone in AdminNoticeTone.values) {
        expect(find.text('Thông báo ${tone.name}'), findsOneWidget);
      }
    });

    for (final size in [const Size(375, 812), const Size(1280, 860)]) {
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

  group('global theme selector', () {
    for (final role in ['expert', 'admin']) {
      for (final size in [const Size(1280, 860), const Size(375, 812)]) {
        testWidgets('$role can switch theme at $size', (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          final api = FixtureApi()..roles = [role];
          final container = await mountAdmin(
            t,
            auth: FakeAuth()..login(),
            adapter: Adapter(api.respond),
          );
          expect(container.read(adminBrightnessProvider), isNull);
          final selector = find.byKey(const ValueKey('admin-theme-selector'));
          for (final (label, expected) in [
            ('Giao diện: Sáng', Brightness.light),
            ('Giao diện: Tối', Brightness.dark),
            ('Giao diện: Hệ thống', null),
          ]) {
            await t.ensureVisible(selector);
            await t.tap(selector);
            await t.pumpAndSettle();
            expect(container.read(adminBrightnessProvider), expected);
            expect(find.bySemanticsLabel(label), findsOneWidget);
          }
          container.read(adminBrightnessProvider.notifier).set(Brightness.dark);
          for (final path in ['/overview', '/frameworks', '/questions']) {
            container.read(routerProvider).go(path);
            await t.pumpAndSettle();
            final card = find.byType(AdminListPage).evaluate().isNotEmpty
                ? find.byType(AdminListPage).first
                : find
                      .descendant(
                        of: find.byType(Paper).first,
                        matching: find.byType(KiteCard),
                      )
                      .first;
            expect(
              KiteColors.of(t.element(card)).card.toARGB32(),
              AdminColors.paper.darkColor.toARGB32(),
              reason: path,
            );
            expect(t.takeException(), isNull, reason: path);
          }
        });
      }
    }

    testWidgets('signed-out access gate offers the theme selector', (t) async {
      final container = await mountAdmin(
        t,
        auth: FakeAuth(),
        adapter: Adapter(FixtureApi().respond),
      );
      final selector = find.byKey(const ValueKey('admin-gate-theme-selector'));
      expect(selector, findsOneWidget);
      await t.tap(selector);
      await t.pumpAndSettle();
      await t.tap(selector);
      await t.pumpAndSettle();
      expect(container.read(adminBrightnessProvider), Brightness.dark);
      expect(t.takeException(), isNull);
    });
  });

  group('screenshots', () {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('components $mode', (t) async {
        t.view.physicalSize = const Size(900, 1500);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(host(gallery(), dark: dark));
        await t.pump(const Duration(milliseconds: 300));
        await capture(t, captureKey, 'admin-components-$mode');
      });
      for (final path in ['/overview', '/frameworks']) {
        testWidgets('app $path $mode', (t) async {
          t.view.physicalSize = const Size(1280, 860);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          const key = ValueKey('admin-app-capture');
          final container = await mountAdmin(
            t,
            auth: FakeAuth()..login(),
            adapter: Adapter(FixtureApi().respond),
            captureKey: key,
          );
          container
              .read(adminBrightnessProvider.notifier)
              .set(dark ? Brightness.dark : Brightness.light);
          container.read(routerProvider).go(path);
          await t.pumpAndSettle();
          await capture(t, key, 'admin-${path.substring(1)}-$mode');
        });
      }
    }
  });
}

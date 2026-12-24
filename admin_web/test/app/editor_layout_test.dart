import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/core/theme/admin_theme.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:kite_ui/shadcn.dart' show ShadInput;
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import 'design_system_test.dart' show loadFonts;

void main() {
  setUpAll(loadFonts);
  for (final (path, label) in [
    ('/technologies/new', 'technology-create'),
    ('/technologies/python', 'technology-edit'),
    ('/skills/new', 'skill-create'),
    ('/skills/skill-1', 'skill-edit'),
  ]) {
    testWidgets('Editor uses available space and preserves draft: $label', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const capture = ValueKey('editor-layout-capture');
      final adapter = Adapter(FixtureApi().respond);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
        captureKey: capture,
      );
      container.read(routerProvider).go(path);
      await tester.pumpAndSettle();
      Finder input(String label) => find.descendant(
        of: find.widgetWithText(LabeledField, label),
        matching: find.byType(ShadInput),
      );
      final name = input('Tên'), code = input('Mã');
      final guide = find.byKey(const ValueKey('admin-editor-guide'));
      expect(tester.getRect(code).right, lessThan(tester.getRect(name).left));
      expect(
        tester.getRect(guide).left,
        greaterThan(tester.getRect(name).right),
      );
      final controller = tester.widget<ShadInput>(name).controller!;
      await tester.enterText(name, 'SYNTHETIC tên đang soạn');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: guide,
          matching: find.text('SYNTHETIC tên đang soạn'),
        ),
        findsOneWidget,
      );
      if (path.endsWith('/new')) {
        expect(tester.widget<ShadInput>(code).enabled, isTrue);
      } else {
        expect(tester.widget<ShadInput>(code).enabled, isFalse);
      }
      for (final dark in [false, true]) {
        container
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        await tester.pumpAndSettle();
        if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] == '1') {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(capture),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              '../output/research/admin-editor-layouts/$label-${dark ? 'dark' : 'light'}.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      for (final size in [
        const Size(375, 1000),
        const Size(844, 390),
        const Size(1920, 1080),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.widget<ShadInput>(name).controller, same(controller));
        expect(controller.text, 'SYNTHETIC tên đang soạn');
        expect(tester.takeException(), isNull);
      }
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    });
  }
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/core/theme/admin_theme.dart';
import 'package:iterprep_admin/shared/navigation/admin_detail_page.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/ai_fixtures.dart';
import '../support/fixtures.dart';
import 'design_system_test.dart' show loadFonts;
import 'question_flows_test.dart' show fixtureQuestion;

void main() {
  setUpAll(loadFonts);

  for (final close in ['button', 'escape', 'barrier', 'back']) {
    testWidgets('Framework drawer preserves filters when closed with $close', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = Adapter(FixtureApi().respond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      final router = c.read(routerProvider);
      router.go('/frameworks');
      await tester.pumpAndSettle();
      final search = tester
          .widget<KiteInput>(find.byType(KiteInput).first)
          .controller!;
      search.text = 'Backend';
      await tester.enterText(find.byType(KiteInput).first, 'Backend');
      await tester.pumpAndSettle();
      router.go('/frameworks/frame-1');
      await tester.pumpAndSettle();
      final drawer = find.byKey(const ValueKey('admin-detail-drawer'));
      expect(drawer, findsOneWidget);
      final rect = tester.getRect(drawer);
      expect(rect.right, 1920);
      expect(rect.width, lessThanOrEqualTo(1920 * .5));
      switch (close) {
        case 'button':
          await tester.tap(find.byKey(const ValueKey('close-detail-drawer')));
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'barrier':
          await tester.tapAt(Offset(rect.left - 16, rect.top + 120));
        case 'back':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.byType(AdminDetailDrawer), findsNothing);
      expect(router.routeInformationProvider.value.uri.path, '/frameworks');
      expect(
        tester.widget<KiteInput>(find.byType(KiteInput).first).controller,
        same(search),
      );
      expect(search.text, 'Backend');
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (path, parent) in [
    ('/questions/question-1', '/questions'),
    ('/reviews/question-1', '/reviews'),
    ('/settings/ai/providers/$pId', '/settings/ai/providers'),
    ('/settings/ai/configs/$cId', '/settings/ai/configs'),
    ('/settings/ai/indexes/$iId', '/settings/ai/indexes'),
  ]) {
    testWidgets('Detail deep link opens a drawer and returns to $parent', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final content = FixtureApi()..roles = ['admin', 'expert'];
      final ai = AiFixtureApi();
      final adapter = Adapter((r) {
        if (r.path == 'admin/questions/question-1') {
          return jsonResponse(fixtureQuestion());
        }
        if (r.path == 'admin/questions') {
          return jsonResponse({
            'items': [fixtureQuestion()],
            'next_cursor': null,
          });
        }
        if (r.path.startsWith('admin/ai/')) return ai.aiRespond(r);
        return content.respond(r);
      });
      const capture = ValueKey('drawer-capture');
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
        captureKey: capture,
      );
      final router = c.read(routerProvider);
      router.go(path);
      await tester.pumpAndSettle();
      expect(find.byType(AdminDetailDrawer), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, path);
      expect(find.text('Quyền quản trị AI'), findsNothing);
      if (path.startsWith('/settings/ai/')) {
        expect(
          adapter.requests.any(
            (r) => r.path.endsWith('/${path.split('/').last}'),
          ),
          isTrue,
        );
      }
      for (final dark in [false, true]) {
        c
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
              '../output/research/admin-detail-drawers/${parent.split('/').last}-${dark ? 'dark' : 'light'}.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('admin-detail-drawer'))).width,
        375 * .5,
      );
      await tester.tap(find.byKey(const ValueKey('close-detail-drawer')));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, parent);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}

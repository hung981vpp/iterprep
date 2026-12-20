import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'design_system_test.dart' show host, loadFonts, captureKey;

void main() {
  setUpAll(loadFonts);

  for (final (width, dark, scale) in [
    (1440.0, false, 1.0),
    (1440.0, true, 1.0),
    (375.0, true, 2.0),
  ]) {
    testWidgets('Confirmation fits width=$width dark=$dark scale=$scale', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      bool? confirmed;
      await t.pumpWidget(
        host(
          Builder(
            builder: (context) => AdminButton(
              'Mở',
              onPressed: () async {
                confirmed = await confirmAction(
                  context,
                  'Đăng xuất khỏi IterPrep?',
                  'Bạn sẽ quay về màn hình đăng nhập. Những thay đổi chưa lưu sẽ không được giữ lại.',
                  confirmLabel: 'Đăng xuất',
                  destructive: false,
                  icon: Icons.logout_rounded,
                );
              },
            ),
          ),
          dark: dark,
          scale: scale,
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('admin-confirm-dialog')),
        findsOneWidget,
      );
      expect(find.text('Đăng xuất khỏi IterPrep?'), findsOneWidget);
      expect(find.text('Đăng xuất').hitTestable(), findsOneWidget);
      expect(find.text('Hủy').hitTestable(), findsOneWidget);
      expect(confirmed, isNull);
      expect(t.takeException(), isNull);
      if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] == '1') {
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(captureKey),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
            '../tmp/admin-kite/screenshots/confirm-${dark ? 'dark' : 'light'}-${width.toInt()}.png',
          );
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.tap(find.text('Hủy'));
      await t.pumpAndSettle();
      expect(confirmed, isFalse);
      expect(find.byKey(const ValueKey('admin-confirm-dialog')), findsNothing);
    });
  }

  testWidgets('Destructive default still requires explicit confirmation', (
    t,
  ) async {
    bool? confirmed;
    await t.pumpWidget(
      host(
        Builder(
          builder: (context) => AdminButton(
            'Mở',
            onPressed: () async {
              confirmed = await confirmAction(
                context,
                'Thu hồi?',
                'Giữ nguyên cảnh báo và quyết định của người dùng.',
              );
            },
          ),
        ),
      ),
    );
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<AdminButton>(find.widgetWithText(AdminButton, 'Xác nhận'))
          .destructive,
      isTrue,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(confirmed, isFalse);
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
    await t.tap(find.text('Xác nhận'));
    await t.pumpAndSettle();
    expect(confirmed, isTrue);
  });
}

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'design_system_test.dart' show host, loadFonts, captureKey;

void main() {
  setUpAll(loadFonts);

  testWidgets('Skeleton fits table, cards, forms and overview in both themes', (
    t,
  ) async {
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.view.devicePixelRatio = 1;
    for (final width in [375.0, 1440.0]) {
      t.view.physicalSize = Size(width, 900);
      for (final brightness in Brightness.values) {
        for (final layout in AdminSkeletonLayout.values) {
          await t.pumpWidget(
            host(
              SizedBox(
                height: layout == AdminSkeletonLayout.table ? 400 : null,
                child: AdminSkeleton(layout: layout),
              ),
              dark: brightness == Brightness.dark,
              scale: 2,
            ),
          );
          await t.pump(const Duration(milliseconds: 300));
          expect(find.bySemanticsLabel('Đang tải…'), findsOneWidget);
          expect(find.byType(TextField), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(
            t.takeException(),
            isNull,
            reason: '$width $brightness $layout',
          );
        }
      }
    }
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('Pulse stops for reduced motion and resumes when enabled', (
    t,
  ) async {
    Widget page(bool reduceMotion) =>
        host(const AdminSkeleton.compact(), reduceMotion: reduceMotion);
    double opacity() => t
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.byType(AdminSkeleton),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await t.pumpWidget(page(false));
    final initial = opacity();
    await t.pump(const Duration(milliseconds: 750));
    expect(opacity(), isNot(initial));
    await t.pumpWidget(page(true));
    await t.pumpAndSettle();
    expect(opacity(), 1);
    expect(t.hasRunningAnimations, isFalse);
    await t.pumpWidget(page(false));
    await t.pump(const Duration(milliseconds: 750));
    expect(opacity(), lessThan(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Table skeleton keeps grid density and the action column width', (
    t,
  ) async {
    for (final height in [24.0, 44.0, 45.0, 46.0, 92.0, 400.0]) {
      await t.pumpWidget(
        host(SizedBox(height: height, child: const AdminSkeleton.table())),
      );
      await t.pump(const Duration(milliseconds: 100));
      if (height >= 46) {
        final header = find.byKey(const ValueKey('skeleton-table-actions-0'));
        // The row's bottom rule occupies 1px of the 44px header.
        expect(t.getSize(header), const Size(112, 43));
        if (height >= 92) {
          final row = find.byKey(const ValueKey('skeleton-table-actions-1'));
          expect(t.getSize(row), const Size(112, 45));
          expect(t.getTopLeft(row).dx, t.getTopLeft(header).dx);
          expect(t.getTopLeft(row).dy - t.getTopLeft(header).dy, 44);
        }
      }
      expect(t.takeException(), isNull, reason: 'height=$height');
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Card surfaces stay stationary and hidden routes stop animating', (
    t,
  ) async {
    Widget page(bool enabled) =>
        host(TickerMode(enabled: enabled, child: const AdminSkeleton.cards()));
    await t.pumpWidget(page(true));
    await t.pump(const Duration(milliseconds: 200));
    expect(t.hasRunningAnimations, isTrue);
    expect(
      find.ancestor(
        of: find.byType(KiteCard).first,
        matching: find.descendant(
          of: find.byType(AdminSkeleton),
          matching: find.byType(FadeTransition),
        ),
      ),
      findsNothing,
      reason:
          'Only placeholder shapes should pulse, not card borders/backgrounds',
    );
    await t.pumpWidget(page(false));
    await t.pumpAndSettle();
    expect(t.hasRunningAnimations, isFalse);
    await t.pumpWidget(page(true));
    await t.pump(const Duration(milliseconds: 200));
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Skeleton light/dark fixture screenshots', (t) async {
    if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] != '1') return;
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final brightness in Brightness.values) {
      for (final layout in [
        AdminSkeletonLayout.overview,
        AdminSkeletonLayout.table,
        AdminSkeletonLayout.form,
        AdminSkeletonLayout.detail,
      ]) {
        await t.pumpWidget(
          host(
            Column(children: [AdminSkeleton(layout: layout)]),
            dark: brightness == Brightness.dark,
            reduceMotion: true,
          ),
        );
        await t.pumpAndSettle();
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(captureKey),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
            '../output/research/admin-skeleton-refresh/${layout.name}-${brightness.name}.png',
          );
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
}

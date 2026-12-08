import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracnghiem247_admin/app/app.dart';
import 'package:tracnghiem247_admin/app/router.dart';
import 'package:tracnghiem247_admin/app/sections.dart';

void main() {
  for (final size in [
    const Size(1440, 900),
    const Size(375, 812),
    const Size(844, 390),
  ]) {
    testWidgets('Admin shell navigates without invented data at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AdminApp(),
        ),
      );
      await tester.pumpAndSettle();
      for (final section in adminSections) {
        container.read(routerProvider).go(section.path);
        await tester.pumpAndSettle();
        expect(find.text('Chưa kết nối dữ liệu'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: section.path);
      }
      if (size.width < 900) {
        await tester.tap(find.text('Menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Khung năng lực · Content Expert'));
        await tester.pumpAndSettle();
        expect(
          container
              .read(routerProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          '/frameworks',
        );
      }
    });
  }
}

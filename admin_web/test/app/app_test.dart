import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/app/sections.dart';

import '../support/fixtures.dart';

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
      final api = FixtureApi();
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: Adapter(api.respond),
      );
      for (final section in adminSections) {
        container.read(routerProvider).go(section.path);
        await tester.pumpAndSettle();
        if (![
          '/frameworks',
          '/skills',
          '/technologies',
          '/questions',
          '/reviews',
          '/settings',
        ].contains(section.path)) {
          expect(find.text('Chưa triển khai chức năng'), findsNothing);
          expect(find.textContaining('Đang tải'), findsNothing);
        }
        expect(tester.takeException(), isNull, reason: section.path);
      }
      for (final route in [
        '/frameworks/new',
        '/frameworks/frame-1',
        '/skills/new',
        '/skills/skill-1',
        '/technologies/new',
        '/technologies/python',
      ]) {
        container.read(routerProvider).go(route);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: route);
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

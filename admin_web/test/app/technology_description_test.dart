import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:kite_ui/shadcn.dart' show ShadInput, ShadSheet;
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import 'content_flows_test.dart' show field, tapText;

void main() {
  testWidgets(
    'Technology description edits round-trip to table and drawer and can be cleared',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FixtureApi();
      api.technologies.single['description'] =
          'Synthetic existing description.';
      final adapter = Adapter(api.respond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      final router = c.read(routerProvider);
      router.go('/technologies/python');
      await tester.pumpAndSettle();
      expect(
        tester.widget<ShadInput>(field('Mô tả')).controller!.text,
        'Synthetic existing description.',
      );
      await tester.enterText(
        field('Mô tả'),
        '  Synthetic revised description.  ',
      );
      await tapText(tester, 'Lưu thay đổi');
      expect(
        api.technologies.single['description'],
        'Synthetic revised description.',
      );
      expect(router.routeInformationProvider.value.uri.path, '/technologies');
      expect(
        find.text('Synthetic revised description.', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('catalog-actions-python')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem chi tiết'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ShadSheet),
          matching: find.text('Synthetic revised description.'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      router.go('/technologies/python');
      await tester.pumpAndSettle();
      await tester.enterText(field('Mô tả'), '   ');
      await tapText(tester, 'Lưu thay đổi');
      expect(api.technologies.single['description'], isNull);
      expect(find.text('Chưa có mô tả', findRichText: true), findsOneWidget);
      final writes = adapter.requests.where((r) => r.method != 'GET').toList();
      expect(writes, hasLength(2));
      expect(writes.last.data['description'], isNull);
      expect(writes.last.data.containsKey('misconceptions'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}

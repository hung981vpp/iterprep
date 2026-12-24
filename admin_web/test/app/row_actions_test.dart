import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart' show LucideIcons, ShadSheet;
import 'package:material_ui/material_ui.dart';
import 'package:iterprep_admin/app/router.dart';

import '../support/fixtures.dart';

void desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  for (final (path, id) in [
    ('/skills', 'skill-1'),
    ('/technologies', 'python'),
  ]) {
    testWidgets('Catalog details and pencil edit stay distinct for $path', (
      tester,
    ) async {
      desktop(tester);
      final api = FixtureApi();
      api.skills.single['description'] = 'SYNTHETIC detail description';
      final adapter = Adapter(api.respond);
      final auth = FakeAuth()..login();
      final c = await mountAdmin(tester, auth: auth, adapter: adapter);
      c.read(routerProvider).go(path);
      await tester.pumpAndSettle();
      final table = tester.widget<KiteDataTable>(find.byType(KiteDataTable));
      expect(table.rowActionIcon, LucideIcons.pencil);
      final trigger = find.byKey(ValueKey('catalog-actions-$id'));
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      expect(find.text('Xóa'), findsNothing);
      final menu = tester.widget<KiteMenu>(
        find.ancestor(of: trigger, matching: find.byType(KiteMenu)).first,
      );
      expect(
        menu.items.singleWhere((i) => i.label == 'Xem chi tiết').icon,
        LucideIcons.eye,
      );
      expect(
        menu.items.singleWhere((i) => i.label == 'Chỉnh sửa').icon,
        LucideIcons.pencil,
      );
      await tester.tap(find.text('Xem chi tiết'));
      await tester.pumpAndSettle();
      final dialog = find.byType(ShadSheet);
      expect(
        tester.widget<ShadSheet>(dialog).constraints!.maxWidth,
        lessThanOrEqualTo(
          tester.view.physicalSize.width / tester.view.devicePixelRatio * .5,
        ),
      );
      expect(
        find.descendant(of: dialog, matching: find.text(id)),
        findsWidgets,
      );
      expect(
        c.read(routerProvider).routeInformationProvider.value.uri.path,
        path,
      );
      if (path == '/skills') {
        expect(
          find.descendant(
            of: dialog,
            matching: find.text('SYNTHETIC detail description'),
          ),
          findsOneWidget,
        );
      }
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chỉnh sửa'));
      await tester.pumpAndSettle();
      expect(
        c.read(routerProvider).routeInformationProvider.value.uri.path,
        '$path/$id',
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final accept in [false, true]) {
    testWidgets('Draft delete is explicit and sends exact revision: $accept', (
      tester,
    ) async {
      desktop(tester);
      final api = FixtureApi();
      api.frames.single['revision'] = 7;
      final adapter = Adapter(api.respond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/frameworks');
      await tester.pumpAndSettle();
      final trigger = find.byKey(const ValueKey('framework-actions-frame-1'));
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      final menu = tester.widget<KiteMenu>(
        find.ancestor(of: trigger, matching: find.byType(KiteMenu)).first,
      );
      final action = menu.items.singleWhere((i) => i.label == 'Xóa bản nháp');
      expect(action.icon, LucideIcons.trash2);
      expect(action.destructive, isTrue);
      expect(
        tester.widget<KiteDataTable>(find.byType(KiteDataTable)).rowActionIcon,
        LucideIcons.eye,
      );
      await tester.tap(find.text('Xóa bản nháp'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method == 'DELETE'), isEmpty);
      await tester.tap(find.text(accept ? 'Xóa bản nháp' : 'Hủy'));
      await tester.pumpAndSettle();
      final deletes = adapter.requests.where((r) => r.method == 'DELETE');
      if (accept) {
        expect(deletes, hasLength(1));
        expect(deletes.single.path, 'admin/content/frameworks/frame-1');
        expect(deletes.single.data, {'expected_revision': 7});
        expect(api.frames, isEmpty);
      } else {
        expect(deletes, isEmpty);
        expect(api.frames, hasLength(1));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Published framework menu has no destructive draft actions', (
    tester,
  ) async {
    desktop(tester);
    final api = FixtureApi();
    api.frames.single['status'] = 'PUBLISHED';
    final adapter = Adapter(api.respond);
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/frameworks');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('framework-actions-frame-1')));
    await tester.pumpAndSettle();
    expect(find.text('Xem chi tiết'), findsOneWidget);
    expect(find.text('Xóa bản nháp'), findsNothing);
    expect(find.text('Chỉnh sửa bản nháp'), findsNothing);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  testWidgets('An account change fences an open draft delete confirmation', (
    tester,
  ) async {
    desktop(tester);
    final api = FixtureApi(), auth = FakeAuth()..login();
    final adapter = Adapter(api.respond);
    final c = await mountAdmin(tester, auth: auth, adapter: adapter);
    c.read(routerProvider).go('/frameworks');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('framework-actions-frame-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa bản nháp'));
    await tester.pumpAndSettle();
    auth.login('different-user');
    await tester.pumpAndSettle();
    if (find.text('Xóa bản nháp').evaluate().isNotEmpty) {
      await tester.tap(find.text('Xóa bản nháp'));
      await tester.pumpAndSettle();
    }
    expect(adapter.requests.where((r) => r.method == 'DELETE'), isEmpty);
    expect(api.frames, hasLength(1));
    expect(tester.takeException(), isNull);
  });
  testWidgets('Stale draft revision is rejected without removing its row', (
    tester,
  ) async {
    desktop(tester);
    final api = FixtureApi();
    final adapter = Adapter((r) {
      if (r.method == 'DELETE') {
        return jsonResponse({
          'detail': {'code': 'revision_conflict'},
        }, status: 409);
      }
      return api.respond(r);
    });
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/frameworks');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('framework-actions-frame-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa bản nháp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa bản nháp'));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r) => r.method == 'DELETE'), hasLength(1));
    expect(api.frames, hasLength(1));
    expect(find.byType(KiteDataTable), findsOneWidget);
    expect(find.textContaining('Đã xóa bản nháp'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Catalog details clear on account change at mobile width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FixtureApi(), auth = FakeAuth()..login();
    api.skills.single['description'] = 'SYNTHETIC previous account detail';
    final adapter = Adapter(api.respond);
    final c = await mountAdmin(tester, auth: auth, adapter: adapter);
    c.read(routerProvider).go('/skills');
    await tester.pumpAndSettle();
    final trigger = find.byKey(const ValueKey('catalog-actions-skill-1'));
    await tester.ensureVisible(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem chi tiết'));
    await tester.pumpAndSettle();
    final dialog = find.byType(ShadSheet);
    expect(
      find.descendant(
        of: dialog,
        matching: find.text('SYNTHETIC previous account detail'),
      ),
      findsOneWidget,
    );
    auth.login('other-account');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: dialog,
        matching: find.text('SYNTHETIC previous account detail'),
      ),
      findsNothing,
    );
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import 'question_flows_test.dart' show fixtureQuestion;

void main() {
  for (final (path, tooltip, action, expected) in [
    ('/frameworks', 'Thao tác khung', 'Xem chi tiết', '/frameworks/frame-1'),
    ('/questions', 'Thao tác', 'Xem câu hỏi', '/questions/question-1'),
    ('/skills', 'Thao tác danh mục', 'Chỉnh sửa', '/skills/skill-1'),
    ('/technologies', 'Thao tác danh mục', 'Chỉnh sửa', '/technologies/python'),
  ]) {
    testWidgets('Kite table opens the exact server identity at $path', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FixtureApi();
      final adapter = Adapter((request) {
        if (request.path == 'admin/questions') {
          return jsonResponse({
            'items': [fixtureQuestion()],
            'next_cursor': 'server-owned-next-page',
          });
        }
        if (request.path == 'admin/questions/question-1') {
          return jsonResponse(fixtureQuestion());
        }
        return api.respond(request);
      });
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      container.read(routerProvider).go(path);
      await tester.pumpAndSettle();
      final grid = tester.widget<KiteDataTable>(find.byType(KiteDataTable));
      expect(grid.paginate, isFalse, reason: 'Keep server pagination');
      expect(grid.columns.every((c) => c.readOnly && !c.enableSorting), isTrue);
      expect(grid.rows, hasLength(1));
      if (path == '/questions') {
        expect(
          grid.rows.single.cells.containsKey('correct_option_id'),
          isFalse,
        );
        expect(find.text('Trang sau'), findsOneWidget);
      }
      final open = find.byWidgetPredicate(
        (widget) => widget is KiteTooltip && widget.message == tooltip,
      );
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        path,
        reason: 'Opening actions must not navigate before choosing an action',
      );
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        expected,
      );
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Kite shell preserves sign-out confirmation and access gate', (
    tester,
  ) async {
    final auth = FakeAuth()..login();
    final api = FixtureApi();
    await mountAdmin(tester, auth: auth, adapter: Adapter(api.respond));
    await tester.tap(find.byKey(const ValueKey('admin-account-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đăng xuất'));
    await tester.pumpAndSettle();
    expect(auth.current.userId, 'user-1');
    await tester.tap(find.text('Đăng xuất'));
    await tester.pumpAndSettle();
    expect(auth.current.userId, isNull);
    expect(find.text('Đăng nhập với Google'), findsOneWidget);
    expect(find.byType(KiteDataTable), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final width in [375.0, 1440.0]) {
    testWidgets('Account dropdown stays reachable at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = FakeAuth()..login();
      final api = FixtureApi();
      await mountAdmin(tester, auth: auth, adapter: Adapter(api.respond));
      final trigger = find.byKey(const ValueKey('admin-account-menu'));
      expect(trigger, findsOneWidget);
      expect(find.text('Chuyên gia thử nghiệm'), findsNothing);
      expect(tester.getRect(trigger).top, lessThan(80));
      expect(tester.getRect(trigger).right, greaterThan(width - 80));
      expect(find.byType(KiteAvatar), findsOneWidget);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      expect(find.text('Chuyên gia thử nghiệm').hitTestable(), findsOneWidget);
      expect(find.text('Chuyên gia nội dung').hitTestable(), findsOneWidget);
      final signOut = find.text('Đăng xuất');
      expect(signOut.hitTestable(), findsOneWidget);
      expect(find.text('Kiểm tra quyền').hitTestable(), findsOneWidget);
      final bounds = tester.getRect(signOut);
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.bottom, lessThanOrEqualTo(900));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Đăng xuất'), findsNothing);
      expect(auth.current.userId, 'user-1');
      expect(tester.takeException(), isNull);
    });
  }
}

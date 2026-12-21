import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart' show ShadInput;
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import 'question_flows_test.dart' show fixtureQuestion;

void main() {
  testWidgets(
    'Sidebar collapses, shows tooltips and keeps navigation selected',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FixtureApi();
      final adapter = Adapter(api.respond);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      final sidebar = find.byKey(const ValueKey('admin-desktop-sidebar'));
      final toggle = find.byKey(const ValueKey('admin-sidebar-toggle'));
      expect(tester.getSize(sidebar).width, 248);
      final contentLeft = tester.getTopLeft(find.byType(KiteDataTable)).dx;
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.getSize(sidebar).width, 72);
      expect(
        tester.getTopLeft(find.byType(KiteDataTable)).dx,
        lessThan(contentLeft),
      );
      expect(find.text('CHUYÊN GIA NỘI DUNG'), findsNothing);
      expect(find.bySemanticsLabel('Mở rộng menu'), findsOneWidget);

      final skills = find.byKey(const ValueKey('admin-nav-/skills'));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(skills));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Kỹ năng'), findsOneWidget);
      await mouse.removePointer();
      await tester.pumpAndSettle();
      await tester.tap(skills);
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/skills',
      );
      expect(tester.getSize(sidebar).width, 72);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == 'Kỹ năng' &&
              w.properties.selected == true,
        ),
        findsOneWidget,
      );
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.getSize(sidebar).width, 248);
      expect(find.text('CHUYÊN GIA NỘI DUNG'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets('Sidebar toggle preserves an unsaved editor', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = Adapter(FixtureApi().respond);
    final container = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    container.read(routerProvider).go('/skills/new');
    await tester.pumpAndSettle();
    final name = find.descendant(
      of: find.widgetWithText(LabeledField, 'Tên'),
      matching: find.byType(ShadInput),
    );
    await tester.enterText(name, 'Unsaved synthetic skill');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const ValueKey('admin-sidebar-toggle')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ShadInput>(name).controller!.text,
        'Unsaved synthetic skill',
      );
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/skills/new',
      );
    }
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Collapsed desktop sidebar keeps the mobile drawer independent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: Adapter(FixtureApi().respond),
    );
    await tester.tap(find.byKey(const ValueKey('admin-sidebar-toggle')));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-sidebar-toggle')), findsNothing);
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('CHUYÊN GIA NỘI DUNG'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('admin-nav-/skills')));
    await tester.pumpAndSettle();
    expect(find.text('Menu'), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('admin-desktop-sidebar'))).width,
      72,
    );
    expect(tester.takeException(), isNull);
  });

  for (final (path, tooltip, expected) in [
    ('/frameworks', 'Mở khung', '/frameworks/frame-1'),
    ('/questions', 'Xem câu hỏi', '/questions/question-1'),
    ('/skills', 'Chỉnh sửa', '/skills/skill-1'),
    ('/technologies', 'Chỉnh sửa', '/technologies/python'),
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
      final open = find.byTooltip(tooltip);
      await tester.ensureVisible(open);
      await tester.tap(open);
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
      expect(find.text('Content Expert').hitTestable(), findsOneWidget);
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

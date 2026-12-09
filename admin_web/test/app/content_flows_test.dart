import 'dart:async';

import 'package:dio/dio.dart' show ResponseBody;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracnghiem247_admin/app/router.dart';
import 'package:tracnghiem247_admin/features/auth/account_provider.dart';
import 'package:tracnghiem247_admin/features/auth/domain/admin_auth.dart';
import 'package:tracnghiem247_admin/shared/widgets/admin_widgets.dart';

import '../support/fixtures.dart';

Future<void> tapText(WidgetTester tester, String text) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final f = find.text(text);
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.35);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.descendant(
  of: find.widgetWithText(LabeledField, label),
  matching: find.byType(CupertinoTextField),
);

void main() {
  testWidgets('Empty, loading and retry states never invent catalog data', (
    tester,
  ) async {
    final api = FixtureApi()..skills.clear();
    final pending = Completer<ResponseBody>();
    var failing = true;
    final adapter = Adapter(
      (r) => r.uri.path.endsWith('/skills') && failing
          ? pending.future
          : api.respond(r),
    );
    final container = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    container.read(routerProvider).go('/skills');
    await tester.pumpAndSettle();
    expect(find.text('Đang tải danh mục…'), findsOneWidget);
    pending.complete(
      jsonResponse({
        'detail': {
          'code': 'database_unavailable',
          'message': 'private server trace',
        },
      }, status: 503),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa kết nối được máy chủ'), findsOneWidget);
    failing = false;
    await tapText(tester, 'Thử lại');
    expect(find.textContaining('Chưa có nội dung.'), findsOneWidget);
    expect(find.text('SQL'), findsNothing);
  });

  testWidgets(
    'Local input validation blocks invalid codes and missing numeric targets',
    (tester) async {
      final api = FixtureApi(), adapter = Adapter((r) => api.respond(r));
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      container.read(routerProvider).go('/technologies/new');
      await tester.pumpAndSettle();
      await tester.enterText(field('Mã'), 'Bad-Code');
      await tester.enterText(field('Tên'), 'Name');
      await tapText(tester, 'Lưu thay đổi');
      expect(find.textContaining('Mã phải bắt đầu'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      container.read(routerProvider).go('/frameworks/new');
      await tester.pumpAndSettle();
      await tapText(tester, 'Thêm kỹ năng vào khung');
      await tester.tap(find.widgetWithText(CupertinoActionSheetAction, 'SQL'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Lưu bản nháp');
      expect(find.textContaining('Nhập trọng số dương'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  testWidgets(
    'Unsigned deep links never render private content or issue API calls',
    (tester) async {
      final auth = FakeAuth(),
          api = FixtureApi(),
          adapter = Adapter((r) => api.respond(r));
      final container = await mountAdmin(tester, auth: auth, adapter: adapter);
      container.read(routerProvider).go('/frameworks/frame-1');
      await tester.pumpAndSettle();
      expect(find.text('Không gian quản trị.'), findsOneWidget);
      expect(find.text('SQL'), findsNothing);
      expect(adapter.requests, isEmpty);
      await tapText(tester, 'Đăng nhập với Google');
      await tapText(tester, 'Đăng nhập với GitHub');
      expect(auth.logins, [LoginProvider.google, LoginProvider.github]);
    },
  );

  testWidgets(
    'Learner denied then explicitly rechecked role admits the account; logout clears forms',
    (tester) async {
      final auth = FakeAuth()..login();
      final api = FixtureApi()..roles = ['learner'];
      final adapter = Adapter(api.respond);
      final container = await mountAdmin(tester, auth: auth, adapter: adapter);
      expect(find.textContaining('chưa được cấp quyền'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.uri.path.contains('/admin/')),
        isEmpty,
      );
      api.roles = ['admin'];
      await tapText(tester, 'Kiểm tra lại quyền');
      container.read(routerProvider).go('/skills/new');
      await tester.pumpAndSettle();
      expect(find.text('Thêm kỹ năng'), findsOneWidget);
      await tester.enterText(field('Tên'), 'Private draft');
      await auth.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Không gian quản trị.'), findsOneWidget);
      expect(find.byType(CupertinoTextField), findsNothing);
    },
  );

  testWidgets(
    'Taxonomy create and edit write through API; repeated taps send one request',
    (tester) async {
      final auth = FakeAuth()..login(),
          api = FixtureApi(),
          adapter = Adapter((r) => api.respond(r));
      final container = await mountAdmin(tester, auth: auth, adapter: adapter);
      container.read(routerProvider).go('/technologies/new');
      await tester.pumpAndSettle();
      await tester.enterText(field('Mã'), 'rust');
      await tester.enterText(field('Tên'), 'Rust');
      await tapText(tester, 'Lưu thay đổi');
      expect(api.technologies.any((t) => t['code'] == 'rust'), isTrue);
      container.read(routerProvider).go('/skills/new');
      await tester.pumpAndSettle();
      await tester.enterText(field('Mã'), 'http');
      await tester.enterText(field('Tên'), 'HTTP');
      await tester.enterText(field('Mô tả'), 'Protocol knowledge');
      await tester.enterText(
        field('Hiểu nhầm thường gặp · mỗi dòng một nội dung'),
        'One\nTwo',
      );
      api.pendingWrite = Completer<void>();
      await Scrollable.ensureVisible(
        tester.element(find.text('Lưu thay đổi')),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      final position = tester.getCenter(find.text('Lưu thay đổi'));
      await tester.tapAt(position);
      await tester.pump();
      await tester.tapAt(position);
      await tester.pump();
      api.pendingWrite!.complete();
      await tester.pumpAndSettle();
      final writes = adapter.requests
          .where((r) => r.method == 'POST' && r.uri.path.endsWith('/skills'))
          .toList();
      expect(writes.length, 1);
      expect((writes.single.data as Map)['misconceptions'], ['One', 'Two']);
      container.read(routerProvider).go('/skills/skill-2');
      await tester.pumpAndSettle();
      await tester.enterText(field('Tên'), 'HTTP basics');
      await tapText(tester, 'Lưu thay đổi');
      expect(api.skills.last['name'], 'HTTP basics');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Create draft with explicit targets then check and publish; published inputs are frozen',
    (tester) async {
      final api = FixtureApi();
      final adapter = Adapter(api.respond);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      container.read(routerProvider).go('/frameworks/new');
      await tester.pumpAndSettle();
      await tapText(tester, 'Thêm kỹ năng vào khung');
      await tester.tap(find.widgetWithText(CupertinoActionSheetAction, 'SQL'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Trọng số · SQL'), '1.5');
      await tester.enterText(field('Mức mục tiêu (theta) · SQL'), '-0.2');
      await tapText(tester, 'Lưu bản nháp');
      final create = adapter.requests.firstWhere(
        (r) => r.method == 'POST' && r.uri.path.endsWith('/frameworks'),
      );
      expect(create.headers['Idempotency-Key'], isNotEmpty);
      expect((create.data as Map).containsKey('version'), isFalse);
      expect(
        ((create.data as Map)['skills'] as List).single['target_theta'],
        -0.2,
      );
      await tapText(tester, 'Kiểm tra khung');
      await tester.enterText(
        field('Ghi chú chuyên gia duyệt'),
        'Fixture-only approval',
      );
      await tapText(tester, 'Công bố khung');
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(api.frames.last['status'], 'PUBLISHED');
      expect(find.text('Lưu kỹ năng'), findsNothing);
      final inputs = tester.widgetList<CupertinoTextField>(
        find.byType(CupertinoTextField),
      );
      expect(inputs.every((f) => !f.enabled), isTrue);
      await tapText(tester, 'Ngừng sử dụng');
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(api.frames.last['status'], 'RETIRED');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Revision conflict preserves edited draft and does not publish unsaved targets',
    (tester) async {
      final api = FixtureApi(), adapter = Adapter((r) => api.respond(r));
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      container.read(routerProvider).go('/frameworks/frame-1');
      await tester.pumpAndSettle();
      await tester.enterText(field('Trọng số · SQL'), '2.0');
      api.conflict = true;
      await tapText(tester, 'Lưu kỹ năng');
      expect(find.textContaining('Bản nháp đã thay đổi'), findsOneWidget);
      expect(
        tester
            .widget<CupertinoTextField>(field('Trọng số · SQL'))
            .controller!
            .text,
        '2.0',
      );
      final button = tester.widget<CupertinoButton>(
        find.descendant(
          of: find.widgetWithText(AdminButton, 'Kiểm tra khung'),
          matching: find.byType(CupertinoButton),
        ),
      );
      expect(button.onPressed, isNull);
      expect(
        adapter.requests.where((r) => r.uri.path.endsWith('/publish')),
        isEmpty,
      );
    },
  );

  testWidgets(
    'Admin cannot publish and revoked access closes private content on backend 403',
    (tester) async {
      final api = FixtureApi()..roles = ['admin'];
      final adapter = Adapter(api.respond);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      container.read(routerProvider).go('/frameworks/frame-1');
      await tester.pumpAndSettle();
      expect(find.text('Công bố khung'), findsNothing);
      expect(find.textContaining('Cần quyền chuyên gia'), findsOneWidget);
      api.contentStatus = 403;
      container.read(routerProvider).go('/technologies');
      await tester.pumpAndSettle();
      expect(find.text('Kiểm tra quyền truy cập.'), findsOneWidget);
      expect(find.text('SQL'), findsNothing);
      api.contentStatus = null;
      api.roles = ['learner'];
      container.invalidate(adminAccountProvider);
      await tapText(tester, 'Kiểm tra lại quyền');
      expect(find.textContaining('chưa được cấp quyền'), findsOneWidget);
    },
  );
}

import 'dart:async';

import 'package:dio/dio.dart' show ResponseBody;

import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/features/auth/account_provider.dart';
import 'package:iterprep_admin/features/auth/domain/admin_auth.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:iterprep_admin/shared/navigation/admin_detail_page.dart';
import 'package:iterprep_admin/shared/widgets/admin_logo.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart' hide Adapter;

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
  matching: find.byType(ShadInput),
);

class _PendingGoogleAuth extends FakeAuth {
  _PendingGoogleAuth({this.unavailable = false});
  final bool unavailable;
  final pending = Completer<void>();
  @override
  String? get unavailableReason =>
      unavailable ? 'Chưa có cấu hình đăng nhập.' : null;
  @override
  Future<void> signIn(LoginProvider provider) {
    logins.add(provider);
    return pending.future;
  }
}

void main() {
  for (final failing in [false, true]) {
    testWidgets('Permission check is quiet and fails closed: error=$failing', (
      tester,
    ) async {
      final auth = FakeAuth();
      final api = FixtureApi();
      final pending = Completer<ResponseBody>();
      final adapter = Adapter(
        (r) => r.uri.path.endsWith('/me') ? pending.future : api.respond(r),
      );
      await mountAdmin(tester, auth: auth, adapter: adapter);
      auth.login();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 20 && adapter.requests.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(find.text('Đang kiểm tra quyền…'), findsOneWidget);
      expect(find.byType(AdminLogo), findsNothing);
      expect(find.byType(AdminSkeleton), findsNothing);
      expect(find.text('Kiểm tra lại quyền'), findsNothing);
      expect(find.text('Đăng xuất'), findsNothing);
      expect(find.text('Khung năng lực'), findsNothing);
      expect(adapter.requests.map((r) => r.uri.path), ['/v1/me']);
      pending.complete(
        failing
            ? jsonResponse({
                'detail': {
                  'code': 'database_unavailable',
                  'message': 'private diagnostic',
                },
              }, status: 503)
            : jsonResponse({
                'id': 'user-1',
                'display_name': 'Fixture admin',
                'roles': ['admin', 'expert'],
              }),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đang kiểm tra quyền…'), findsNothing);
      if (failing) {
        expect(find.text('Kiểm tra lại quyền'), findsOneWidget);
        expect(find.text('Đăng xuất'), findsOneWidget);
        expect(
          find.textContaining('Chưa kết nối được máy chủ'),
          findsOneWidget,
        );
        expect(find.textContaining('private diagnostic'), findsNothing);
        expect(
          adapter.requests.where((r) => r.uri.path.contains('/admin/')),
          isEmpty,
        );
      } else {
        expect(find.text('Kiểm tra lại quyền'), findsNothing);
        expect(
          adapter.requests.any((r) => r.uri.path.contains('/admin/')),
          isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Google sign-in stays single-flight and failure never grants access',
    (tester) async {
      final auth = _PendingGoogleAuth();
      final adapter = Adapter(FixtureApi().respond);
      await mountAdmin(tester, auth: auth, adapter: adapter);
      final button = find.text('Đăng nhập với Google');
      expect(find.text('Đăng nhập với GitHub'), findsNothing);
      await tester.tap(button);
      await tester.pump();
      expect(
        tester
            .widget<AdminButton>(
              find.widgetWithText(AdminButton, 'Đăng nhập với Google'),
            )
            .busy,
        isTrue,
      );
      await tester.tap(button, warnIfMissed: false);
      expect(auth.logins, [LoginProvider.google]);
      auth.pending.completeError(const AuthFailure('Đăng nhập thử thất bại.'));
      await tester.pumpAndSettle();
      expect(find.text('Đăng nhập thử thất bại.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ShadToast),
          matching: find.text('Đăng nhập thử thất bại.'),
        ),
        findsOneWidget,
      );
      expect(find.byType(FeedbackPanel), findsNothing);
      expect(find.byKey(const ValueKey('admin-sign-in-waiting')), findsNothing);
      expect(
        tester
            .widget<AdminButton>(
              find.widgetWithText(AdminButton, 'Đăng nhập với Google'),
            )
            .busy,
        isFalse,
      );
      expect(auth.current.userId, isNull);
      expect(adapter.requests, isEmpty);
    },
  );

  testWidgets(
    'Launched OAuth shows neutral loading, permits retry and never claims sign-in',
    (tester) async {
      final auth = _PendingGoogleAuth();
      final adapter = Adapter(FixtureApi().respond);
      await mountAdmin(tester, auth: auth, adapter: adapter);
      await tester.tap(find.text('Đăng nhập với Google'));
      await tester.pump();
      auth.pending.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('Đang chờ đăng nhập…'), findsOneWidget);
      expect(find.text('Đang chờ đăng nhập…'), findsNothing);
      expect(
        find.byKey(const ValueKey('admin-sign-in-waiting')),
        findsOneWidget,
      );
      expect(find.byType(FeedbackPanel), findsNothing);
      expect(auth.current.userId, isNull);
      expect(adapter.requests, isEmpty);

      // Closing the external provider must not leave the retry action disabled.
      await tester.tap(find.text('Đăng nhập với Google'));
      await tester.pump();
      expect(auth.logins, [LoginProvider.google, LoginProvider.google]);
      expect(adapter.requests, isEmpty);

      // A real callback failure replaces the waiting indicator with its safe error.
      auth.events.add(const AdminSession(message: 'Chưa hoàn tất đăng nhập.'));
      await tester.pump();
      expect(find.byKey(const ValueKey('admin-sign-in-waiting')), findsNothing);
      expect(find.text('Chưa hoàn tất đăng nhập.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ShadToast),
          matching: find.text('Chưa hoàn tất đăng nhập.'),
        ),
        findsOneWidget,
      );
      expect(find.byType(FeedbackPanel), findsNothing);
      expect(adapter.requests, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Unavailable Google configuration cannot dispatch sign-in', (
    tester,
  ) async {
    final auth = _PendingGoogleAuth(unavailable: true);
    final adapter = Adapter(FixtureApi().respond);
    await mountAdmin(tester, auth: auth, adapter: adapter);
    expect(find.text('Chưa có cấu hình đăng nhập.'), findsOneWidget);
    await tester.tap(find.text('Đăng nhập với Google'), warnIfMissed: false);
    await tester.pump();
    expect(auth.logins, isEmpty);
    expect(adapter.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('Đang tải danh mục…'), findsOneWidget);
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
      await dismissAdminToast(tester);
      container.read(routerProvider).go('/frameworks/new');
      await tester.pumpAndSettle();
      await tapText(tester, 'Thêm kỹ năng vào khung');
      await tester.tap(find.widgetWithText(AdminChoiceOption, 'SQL'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Lưu bản nháp');
      expect(find.textContaining('Nhập trọng số lớn hơn 0'), findsOneWidget);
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
      expect(find.text('Đăng nhập'), findsOneWidget);
      expect(find.text('SQL'), findsNothing);
      expect(adapter.requests, isEmpty);
      await tester.tap(find.text('Đăng nhập với Google'));
      // OAuth waiting is intentionally indeterminate; there is no settled frame.
      await tester.pump();
      expect(find.text('Đăng nhập với GitHub'), findsNothing);
      expect(auth.logins, [LoginProvider.google]);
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
      expect(find.text('Đăng nhập'), findsOneWidget);
      expect(find.byType(ShadInput), findsNothing);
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
      await tester.enterText(
        field('Mô tả'),
        'Synthetic technology description.',
      );
      await tapText(tester, 'Lưu thay đổi');
      expect(api.technologies.any((t) => t['code'] == 'rust'), isTrue);
      expect(
        api.technologies.firstWhere((t) => t['code'] == 'rust')['description'],
        'Synthetic technology description.',
      );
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
      await tester.tap(find.widgetWithText(AdminChoiceOption, 'SQL'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Trọng số · SQL'), '1.5');
      await tester.enterText(field('Mức năng lực cần đạt · SQL'), '-0.2');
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
      final inputs = tester.widgetList<ShadInput>(
        find.descendant(
          of: find.byType(AdminDetailDrawer),
          matching: find.byType(ShadInput),
        ),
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
        tester.widget<ShadInput>(field('Trọng số · SQL')).controller!.text,
        '2.0',
      );
      final button = tester.widget<ShadButton>(
        find.descendant(
          of: find.widgetWithText(AdminButton, 'Kiểm tra khung'),
          matching: find.byType(ShadButton),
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

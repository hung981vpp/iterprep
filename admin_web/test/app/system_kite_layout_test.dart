import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_list_page.dart';

import '../support/fixtures.dart';
import '../support/ai_fixtures.dart';

void desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

const account = {
  'id': 'target',
  'display_name': 'Synthetic learner',
  'account_status': 'ACTIVE',
  'roles': ['learner'],
};

void main() {
  for (final populated in [false, true]) {
    testWidgets(
      'Dashboard uses server counts and safe empty charts: $populated',
      (tester) async {
        desktop(tester);
        final api = FixtureApi()..roles = ['admin'];
        final adapter = Adapter((r) {
          if (r.path == 'admin/console/overview') {
            return jsonResponse({
              'observed_at': 'SYNTHETIC',
              'accounts': 8,
              'locked_accounts': 1,
              'open_reports': 0,
              'expired_ai_jobs': 0,
              'ai_average_duration_seconds': null,
              'questions': populated
                  ? {'APPROVED': 3, 'DRAFT': 1}
                  : {'DRAFT': 0},
              'assessments': {},
              'sources': {},
              'ai_jobs': {},
            });
          }
          return api.respond(r);
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/overview');
        await tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is KiteStat &&
                w.label == 'Ngân hàng câu hỏi' &&
                w.value == (populated ? '4' : '0'),
          ),
          findsOneWidget,
        );
        expect(
          find.byType(KiteDonut),
          populated ? findsOneWidget : findsNothing,
        );
        if (populated) {
          final chart = tester.widget<KiteDonut>(find.byType(KiteDonut));
          expect(chart.slices.map((s) => s.value), [3, 1]);
          expect(chart.slices.map((s) => s.label), ['Đã duyệt', 'Bản nháp']);
        }
        expect(find.byType(KiteBarRow), findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final expert in [false, true]) {
    testWidgets(
      'Dashboard keeps unknown counts and Expert shortcuts distinct: $expert',
      (tester) async {
        desktop(tester);
        final api = FixtureApi()..roles = ['admin', if (expert) 'expert'];
        final adapter = Adapter((r) {
          if (r.path == 'admin/console/overview') {
            return jsonResponse({
              'observed_at': '2026-12-24T04:58:12.429279+00:00',
              'accounts': 8,
              'locked_accounts': 0,
              'assessments': {'COMPLETED': -1},
              'questions': null,
              'sources': {},
              'ai_jobs': null,
              'open_reports': null,
              'expired_ai_jobs': null,
              'ai_average_duration_seconds': null,
            });
          }
          if (r.path == 'admin/questions') {
            return jsonResponse({'items': [], 'next_cursor': null});
          }
          return api.respond(r);
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/overview');
        await tester.pumpAndSettle();
        for (final label in [
          'Phiên đánh giá',
          'Ngân hàng câu hỏi',
          'Tác vụ AI',
        ]) {
          expect(
            find.byWidgetPredicate(
              (w) => w is KiteStat && w.label == label && w.value == '—',
            ),
            findsOneWidget,
          );
        }
        expect(find.text('Chưa có số liệu từ máy chủ'), findsNWidgets(3));
        expect(find.byType(KiteDonut), findsNothing);
        expect(find.textContaining('04:58 · 24/12/2026 UTC'), findsOneWidget);
        final tasks = find.byKey(const ValueKey('dashboard-attention'));
        final review = find.descendant(
          of: tasks,
          matching: find.text('Kiểm duyệt'),
        );
        expect(review, expert ? findsOneWidget : findsNothing);
        expect(
          find.descendant(of: tasks, matching: find.text('Phản ánh')),
          expert ? findsOneWidget : findsNothing,
        );
        if (expert) {
          await press(tester, review);
          expect(
            c.read(routerProvider).routerDelegate.currentConfiguration.uri.path,
            '/reviews',
          );
        }
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Desktop account menu retains exact target, CAS, confirmation and receipt key',
    (tester) async {
      desktop(tester);
      final api = FixtureApi()..roles = ['admin'];
      final adapter = Adapter((r) {
        if (r.path == 'admin/console/accounts') {
          return jsonResponse({
            'items': [
              {...account, 'id': 'other'},
              account,
            ],
            'next_cursor': null,
          });
        }
        if (r.path.endsWith('/role')) {
          return jsonResponse({'status': 'APPLIED'});
        }
        return api.respond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/accounts');
      await tester.pumpAndSettle();
      expect(find.byType(AdminListPage), findsOneWidget);
      expect(find.byType(KiteDataTable), findsOneWidget);
      expect(find.text('Khóa tài khoản'), findsNothing);
      await press(tester, find.byKey(const ValueKey('console-row-target')));
      await press(tester, find.text('Cấp quyền chuyên gia nội dung'));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await press(tester, find.text('Xác nhận'));
      final write = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(write.path, 'admin/console/accounts/target/role');
      expect(write.data, {
        'expected_status': 'ACTIVE',
        'expected_roles': ['learner'],
        'role': 'expert',
        'grant': true,
        'reason_code': 'ADMINISTRATIVE',
      });
      expect(write.headers['Idempotency-Key'], isNotEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final change in ['none', 'account', 'same-user', 'logout']) {
    testWidgets(
      'Account detail is read-only and bound to its session: $change',
      (tester) async {
        desktop(tester);
        if (change == 'none') {
          tester.view.physicalSize = const Size(375, 812);
          tester.platformDispatcher.textScaleFactorTestValue = 1.5;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final auth = FakeAuth()..login();
        final api = FixtureApi()..roles = ['admin'];
        final adapter = Adapter((r) {
          if (r.path == 'admin/console/accounts') {
            return jsonResponse({
              'items': [
                {
                  ...account,
                  'updated_at': '2026-12-24T05:00:00Z',
                  if (change != 'none')
                    'last_mobile_login_at': '2026-12-24T06:30:00Z',
                },
              ],
              'next_cursor': null,
            });
          }
          return api.respond(r);
        });
        final c = await mountAdmin(tester, auth: auth, adapter: adapter);
        c.read(routerProvider).go('/accounts');
        await tester.pumpAndSettle();
        final reads = adapter.requests.length;
        if (change != 'none') {
          expect(find.byTooltip('Xem chi tiết tài khoản'), findsNothing);
          await press(tester, find.byKey(const ValueKey('console-row-target')));
        }
        await press(tester, find.text('Xem chi tiết'));
        final details = find.byKey(const ValueKey('account-details-target'));
        expect(details, findsOneWidget);
        expect(
          find.descendant(of: details, matching: find.text('target')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: details,
            matching: find.text('05:00 · 24/12/2026 UTC'),
          ),
          findsOneWidget,
        );
        expect(
          find.text('Đây không phải thời điểm đăng nhập gần nhất.'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: details,
            matching: find.text(
              change == 'none' ? 'Chưa ghi nhận' : '06:30 · 24/12/2026 UTC',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Chỉ tính phiên Mobile đã được ghi nhận, không bao gồm Admin.',
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: details, matching: find.text('Đã cấp')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: details, matching: find.text('Chưa cấp')),
          findsNWidgets(2),
        );
        expect(adapter.requests.length, reads);
        if (change == 'account') auth.login('user-2');
        if (change == 'same-user') auth.login();
        if (change == 'logout') await auth.signOut();
        await tester.pumpAndSettle();
        if (change == 'none') {
          await tester.tap(find.text('Đóng'));
          await tester.pumpAndSettle();
        }
        expect(details, findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Account change fences an already opened desktop row menu', (
    tester,
  ) async {
    desktop(tester);
    final auth = FakeAuth()..login();
    final api = FixtureApi()..roles = ['admin'];
    final adapter = Adapter((r) {
      if (r.path == 'admin/console/accounts') {
        return jsonResponse({
          'items': [account],
          'next_cursor': null,
        });
      }
      return api.respond(r);
    });
    final c = await mountAdmin(tester, auth: auth, adapter: adapter);
    c.read(routerProvider).go('/accounts');
    await tester.pumpAndSettle();
    await press(tester, find.byKey(const ValueKey('console-row-target')));
    auth.login('user-2');
    await tester.pumpAndSettle();
    if (find.text('Khóa tài khoản').evaluate().isNotEmpty) {
      await press(tester, find.text('Khóa tài khoản'));
    }
    expect(find.text('Xác nhận thao tác'), findsNothing);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final section in ['audit', 'imports']) {
    testWidgets(
      'Desktop $section preserves safe details and server cursor without commands',
      (tester) async {
        desktop(tester);
        final api = FixtureApi()..roles = ['admin'];
        final reads = <RequestOptions>[];
        final adapter = Adapter((r) {
          if (r.path == 'admin/console/$section') {
            reads.add(r);
            return jsonResponse({
              'items': [
                {
                  'id': 'safe-record',
                  'action': 'framework.publish',
                  'entity_type': 'framework',
                  'entity_id': 'exact-frame',
                  'actor_user_id': 'synthetic-expert',
                  'outcome': 'ALLOWED',
                  'reason_code': 'QUALITY',
                  'package_name': 'synthetic-pack',
                  'package_version': '1.0',
                  'artifact_sha256': hash,
                  'data_class': 'SYNTHETIC',
                  'item_count': 3,
                  'created_at': '2026-12-19T00:00:00Z',
                },
              ],
              'next_cursor': r.queryParameters['after'] == null ? 'next' : null,
            });
          }
          return api.respond(r);
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c
            .read(routerProvider)
            .go(section == 'imports' ? '/overview/imports' : '/audit');
        await tester.pumpAndSettle();
        expect(find.byType(KiteDataTable), findsOneWidget);
        await press(tester, find.text('Trang tiếp'));
        expect(reads.last.queryParameters['after'], 'next');
        await press(
          tester,
          find.byKey(const ValueKey('console-row-safe-record')),
        );
        await press(tester, find.text('Xem chi tiết'));
        expect(
          find.text(
            section == 'audit'
                ? 'Đối tượng: exact-frame'
                : 'SHA-256 gói: $hash',
          ),
          findsOneWidget,
        );
        expect(find.text('Khóa tài khoản'), findsNothing);
        await press(tester, find.text('Đóng'));
        await press(tester, find.text('Trang trước'));
        expect(reads.last.queryParameters['after'], isNull);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (resource, id) in [
    ('providers', pId),
    ('configs', cId),
    ('indexes', iId),
  ]) {
    testWidgets(
      'Desktop AI $resource opens exact server record with scoped guidance',
      (tester) async {
        desktop(tester);
        final api = AiFixtureApi();
        final adapter = Adapter(api.aiRespond);
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/settings/ai/$resource');
        await tester.pumpAndSettle();
        expect(find.byType(KiteDataTable), findsOneWidget);
        expect(find.text('1 bản ghi trên trang này'), findsOneWidget);
        expect(
          find.textContaining('Cần xác minh đầy đủ trước khi kích hoạt'),
          resource == 'providers' ? findsNothing : findsOneWidget,
        );
        await press(
          tester,
          find.byWidgetPredicate(
            (widget) => widget is KiteTooltip && widget.message == 'Thao tác',
          ),
        );
        await press(tester, find.text('Xem chi tiết'));
        expect(
          c.read(routerProvider).routeInformationProvider.value.uri.path,
          '/settings/ai/$resource/$id',
        );
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Desktop Expert cannot load Admin console or AI records', (
    tester,
  ) async {
    desktop(tester);
    final api = FixtureApi()..roles = ['expert'];
    final adapter = Adapter(api.respond);
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    for (final route in [
      '/overview',
      '/accounts',
      '/audit',
      '/settings/ai/providers',
    ]) {
      c.read(routerProvider).go(route);
      await tester.pumpAndSettle();
      expect(find.byType(KiteDataTable), findsNothing);
    }
    expect(
      adapter.requests.where(
        (r) =>
            r.path.startsWith('admin/console/') ||
            r.path.startsWith('admin/ai/'),
      ),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });
}

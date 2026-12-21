import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_empty_state.dart';
import 'package:iterprep_admin/shared/widgets/admin_error_state.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';

import '../support/fixtures.dart';
import 'design_system_test.dart' show host;

void main() {
  for (final route in ['/overview', '/frameworks', '/settings/ai/providers']) {
    testWidgets(
      'Persistent load error at $route retains safe message and exact retry',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = FixtureApi()..roles = ['admin', 'expert'];
        final adapter = Adapter((r) {
          if (r.path == 'me') return api.respond(r);
          return jsonResponse({
            'detail': {
              'code': 'database_unavailable',
              'message': 'PRIVATE_TRACE_CANARY',
            },
          }, status: 503);
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go(route);
        await tester.pumpAndSettle();
        expect(find.byType(AdminErrorState), findsOneWidget);
        expect(find.byType(AdminEmptyState), findsNothing);
        expect(find.byType(KiteAlert), findsNothing);
        expect(find.textContaining('PRIVATE_TRACE_CANARY'), findsNothing);
        final path = route == '/overview'
            ? 'admin/console/overview'
            : route == '/frameworks'
            ? 'admin/content/frameworks'
            : 'admin/ai/providers';
        final before = adapter.requests.where((r) => r.path == path).length;
        expect(before, greaterThan(0));
        await tester.ensureVisible(find.text('Thử lại'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(
          adapter.requests.where((r) => r.path == path).length,
          before + 1,
        );
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Error illustration scrolls in a short viewport with large text',
    (tester) async {
      tester.view.physicalSize = const Size(375, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var calls = 0;
      await tester.pumpWidget(
        host(
          SizedBox(
            height: 180,
            child: FeedbackPanel(
              'Chưa kết nối được máy chủ. Vui lòng thử lại.',
              title: 'Chưa tải được tổng quan',
              tone: AdminNoticeTone.error,
              onRetry: () => calls++,
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa tải được tổng quan'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('admin-error-illustration')),
        findsOneWidget,
      );
      expect(calls, 0);
      await tester.ensureVisible(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại'));
      expect(calls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Persistent guidance keeps title, message and warning severity without alert borders',
    (tester) async {
      await tester.pumpWidget(
        host(
          const FeedbackPanel(
            'Kiểm tra nguồn và xác nhận trước khi công bố.',
            title: 'Cần chuyên gia duyệt',
            tone: AdminNoticeTone.warning,
          ),
        ),
      );
      expect(find.text('Cần chuyên gia duyệt'), findsOneWidget);
      expect(
        find.text('Kiểm tra nguồn và xác nhận trước khi công bố.'),
        findsOneWidget,
      );
      expect(find.byType(AdminErrorState), findsNothing);
      expect(find.byType(KiteAlert), findsNothing);
      expect(find.text('Thử lại'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

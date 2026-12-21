import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/shadcn.dart' show ShadInput;
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_empty_state.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';

import '../support/fixtures.dart';
import 'design_system_test.dart' show host;

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'Filtered empty frameworks clear filters without mutations at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final adapter = Adapter(FixtureApi().respond);
        await mountAdmin(tester, auth: FakeAuth()..login(), adapter: adapter);
        await tester.tap(find.text('Trạng thái: Tất cả'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(AdminChoiceOption, 'Đã công bố'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(ShadInput),
          'missing synthetic query',
        );
        await tester.pumpAndSettle();
        expect(find.text('Không tìm thấy khung phù hợp'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('admin-empty-illustration')),
          findsOneWidget,
        );
        expect(find.byType(FeedbackPanel), findsNothing);
        final clear = find.descendant(
          of: find.byType(AdminEmptyState),
          matching: find.text('Xóa bộ lọc'),
        );
        await tester.ensureVisible(clear);
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(find.byType(AdminEmptyState), findsNothing);
        expect(find.text('Trạng thái: Tất cả'), findsOneWidget);
        expect(
          tester.widget<ShadInput>(find.byType(ShadInput)).controller!.text,
          isEmpty,
        );
        expect(find.text('Backend Developer'), findsOneWidget);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'An actually empty list opens the existing draft form explicitly',
    (tester) async {
      final api = FixtureApi()..frames.clear();
      final adapter = Adapter(api.respond);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      expect(find.text('Chưa có khung năng lực'), findsOneWidget);
      expect(find.text('Xóa bộ lọc'), findsNothing);
      final create = find.descendant(
        of: find.byType(AdminEmptyState),
        matching: find.text('Tạo bản nháp'),
      );
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/frameworks/new',
      );
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets('Request failure remains an error rather than an empty list', (
    tester,
  ) async {
    final api = FixtureApi()..contentStatus = 503;
    await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: Adapter(api.respond),
    );
    expect(find.byType(AdminEmptyState), findsNothing);
    expect(find.byType(FeedbackPanel), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets(
    'Illustrated empty state scrolls with large text in a short viewport',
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
            child: AdminEmptyState(
              title: 'Không tìm thấy khung phù hợp',
              description:
                  'Thử đổi từ khóa hoặc xóa bộ lọc để xem thêm khung năng lực.',
              actionLabel: 'Xóa bộ lọc',
              onAction: () => calls++,
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final action = find.text('Xóa bộ lọc');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      expect(calls, 1);
      expect(tester.takeException(), isNull);
    },
  );
}

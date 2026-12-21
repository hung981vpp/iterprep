import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/shadcn.dart' hide Adapter;
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_empty_state.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';

import '../support/fixtures.dart';
import '../support/ai_fixtures.dart';
import 'question_flows_test.dart' show fixtureQuestion;

Future<void> tap(WidgetTester tester, Finder target) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> select(WidgetTester tester, String trigger, String option) async {
  await tap(tester, find.text(trigger));
  await tap(tester, find.widgetWithText(AdminChoiceOption, option));
}

Finder get emptyClear => find.descendant(
  of: find.byType(AdminEmptyState),
  matching: find.text('Xóa bộ lọc'),
);

void main() {
  for (final width in [390.0, 1440.0]) {
    for (final (route, name) in [
      ('/skills', 'SQL'),
      ('/technologies', 'Python'),
    ]) {
      testWidgets('Catalog $route resets search and status at $width', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final adapter = Adapter(FixtureApi().respond);
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go(route);
        await tester.pumpAndSettle();
        await select(tester, 'Trạng thái: Tất cả', 'Đang hoạt động');
        await tester.enterText(find.byType(ShadInput), 'missing synthetic');
        await tester.pumpAndSettle();
        expect(find.byType(AdminEmptyState), findsOneWidget);
        expect(find.byType(FeedbackPanel), findsNothing);
        await tap(tester, emptyClear);
        expect(find.byType(AdminEmptyState), findsNothing);
        expect(find.text(name), findsOneWidget);
        expect(find.text('Trạng thái: Tất cả'), findsOneWidget);
        expect(
          tester.widget<ShadInput>(find.byType(ShadInput)).controller!.text,
          isEmpty,
        );
        expect(find.text('Xóa bộ lọc'), findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final review in [false, true]) {
    testWidgets(
      'Question reset clears server query/cursor and keeps review scope=$review',
      (tester) async {
        final api = FixtureApi();
        final reads = <RequestOptions>[];
        final adapter = Adapter((r) {
          if (r.path != 'admin/questions') return api.respond(r);
          reads.add(r);
          return jsonResponse({
            'items': r.queryParameters['search'] == 'missing'
                ? []
                : [fixtureQuestion()],
            'next_cursor': r.queryParameters['cursor'] == null
                ? 'page-two'
                : null,
          });
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go(review ? '/reviews' : '/questions');
        await tester.pumpAndSettle();
        await select(tester, 'Cấp độ: Tất cả', 'Fresher');
        await select(tester, 'Kỹ năng: Tất cả', 'SQL');
        await select(tester, 'Công nghệ: Tất cả', 'Python');
        await tap(tester, find.text('Trang sau'));
        expect(reads.last.queryParameters['cursor'], 'page-two');
        await tester.enterText(find.byType(ShadInput), 'missing');
        await tap(tester, find.text('Tìm kiếm'));
        expect(reads.last.queryParameters['search'], 'missing');
        await tap(tester, emptyClear);
        expect(reads.last.queryParameters['search'], isEmpty);
        for (final k in ['level', 'skill_id', 'technology', 'cursor']) {
          expect(reads.last.queryParameters[k], isNull, reason: k);
        }
        expect(
          reads.last.queryParameters['status'],
          review ? 'IN_REVIEW' : isNull,
        );
        expect(
          tester.widget<ShadInput>(find.byType(ShadInput)).controller!.text,
          isEmpty,
        );
        // A not-yet-submitted edit can be cleared without issuing a search.
        final count = reads.length;
        await tester.enterText(find.byType(ShadInput), 'not applied');
        await tester.pumpAndSettle();
        await tap(tester, find.text('Xóa bộ lọc'));
        expect(reads.length, count);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final section in ['accounts', 'sources', 'reports', 'audit']) {
    testWidgets(
      'Console $section clears supported filters and pagination only',
      (tester) async {
        final api = FixtureApi()..roles = ['admin', 'expert'];
        final reads = <RequestOptions>[];
        final adapter = Adapter((r) {
          if (r.path != 'admin/console/$section') return api.respond(r);
          reads.add(r);
          return jsonResponse({
            'items': [],
            'next_cursor': r.queryParameters['after'] == null ? 'next' : null,
          });
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/$section');
        await tester.pumpAndSettle();
        final hasSearch = section != 'reports';
        final hasStatus = section != 'audit';
        if (hasSearch) {
          await tester.enterText(find.byType(ShadInput), 'synthetic');
          await tap(tester, find.text('Tìm kiếm'));
          expect(reads.last.queryParameters['search'], 'synthetic');
        }
        if (hasStatus) {
          await select(
            tester,
            'Trạng thái: Tất cả',
            section == 'reports' ? 'Mới' : 'Đang hoạt động',
          );
          expect(
            reads.last.queryParameters['status'],
            section == 'reports' ? 'OPEN' : 'ACTIVE',
          );
        }
        await tap(tester, find.text('Trang tiếp'));
        expect(reads.last.queryParameters['after'], 'next');
        await tap(tester, emptyClear);
        expect(reads.last.queryParameters, isEmpty);
        if (hasSearch) {
          expect(
            tester.widget<ShadInput>(find.byType(ShadInput)).controller!.text,
            isEmpty,
          );
        }
        expect(find.text('Xóa bộ lọc'), findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final resource in ['providers', 'configs']) {
    testWidgets(
      'AI $resource resets purpose/status and cursor without mutations',
      (tester) async {
        final api = AiFixtureApi();
        final reads = <RequestOptions>[];
        final endpoint = resource == 'configs' ? 'operation-configs' : resource;
        final adapter = Adapter((r) {
          if (r.path != 'admin/ai/$endpoint') return api.aiRespond(r);
          reads.add(r);
          return jsonResponse(
            envelope({
              'items': [],
              'next_cursor': r.queryParameters['cursor'] == null
                  ? 'next'
                  : null,
            }),
          );
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/settings/ai/$resource');
        await tester.pumpAndSettle();
        if (resource == 'providers') {
          await select(tester, 'Mục đích: Tất cả', 'Tìm kiếm ngữ nghĩa');
        }
        await select(tester, 'Trạng thái: Tất cả', 'Bản nháp');
        expect(
          reads.last.queryParameters[resource == 'providers'
              ? 'state'
              : 'status'],
          'DRAFT',
        );
        await tap(tester, find.text('Trang tiếp'));
        expect(reads.last.queryParameters['cursor'], 'next');
        await tap(tester, emptyClear);
        expect(reads.last.queryParameters, {'limit': 25});
        expect(find.text('Xóa bộ lọc'), findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

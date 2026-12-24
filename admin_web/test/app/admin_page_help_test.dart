import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_list_page.dart';

import '../support/fixtures.dart';
import '../support/ai_fixtures.dart';
import 'design_system_test.dart' show host;

const trigger = ValueKey('admin-page-help-trigger');
const panel = ValueKey('admin-page-help-panel');

void main() {
  testWidgets(
    'Help opens on hover, stays readable across the gap and retains touch dismissal',
    (tester) async {
      final text = TextEditingController(text: 'SYNTHETIC draft');
      addTearDown(text.dispose);
      var edits = 0;
      await tester.pumpWidget(
        host(
          SizedBox(
            height: 500,
            child: AdminListPage(
              description: 'Giải thích chức năng của trang.',
              helpTitle: 'Hướng dẫn trang mẫu',
              helpSteps: const [
                'Tìm nội dung cần xem.',
                'Mở chi tiết để đối chiếu.',
              ],
              helpNotes: const ['Xem hướng dẫn không thay đổi dữ liệu.'],
              toolbar: [
                SizedBox(
                  width: 260,
                  child: KiteInput(controller: text, onChanged: (_) => edits++),
                ),
              ],
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      expect(find.byKey(panel), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.moveTo(tester.getCenter(find.byKey(trigger)));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsOneWidget);
      await mouse.moveTo(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(panel), findsOneWidget);
      await mouse.moveTo(tester.getCenter(find.byKey(panel)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(panel), findsOneWidget);
      await mouse.moveTo(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing);
      await mouse.removePointer();
      for (final close in ['escape', 'outside', 'button']) {
        await tester.tap(find.byKey(trigger));
        await tester.pumpAndSettle();
        expect(find.text('Hướng dẫn trang mẫu'), findsOneWidget);
        expect(find.text('Cách sử dụng'), findsOneWidget);
        expect(find.text('Bạn cần biết'), findsOneWidget);
        if (close == 'escape') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else if (close == 'outside') {
          await tester.tapAt(const Offset(10, 10));
        } else {
          await tester.tap(find.byKey(const ValueKey('admin-page-help-close')));
        }
        await tester.pumpAndSettle();
        expect(find.byKey(panel), findsNothing);
      }
      expect(text.text, 'SYNTHETIC draft');
      expect(edits, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    for (final size in [const Size(375, 540), const Size(1280, 900)]) {
      testWidgets(
        'Help fits $size dark=$dark with large text and scrollable content',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            host(
              SizedBox(
                height: size.height - 48,
                child: AdminListPage(
                  description: 'Nội dung hướng dẫn rõ ràng.',
                  helpSteps: List.generate(
                    8,
                    (i) =>
                        'Bước ${i + 1}: kiểm tra thông tin và mở chi tiết để đối chiếu nội dung trước khi xác nhận.',
                  ),
                  helpNotes: const ['Cuối hướng dẫn'],
                  toolbar: const [],
                  child: const SizedBox.shrink(),
                ),
              ),
              dark: dark,
              scale: 1.5,
              reduceMotion: true,
            ),
          );
          await tester.tap(find.byKey(trigger));
          await tester.pumpAndSettle();
          final rect = tester.getRect(find.byKey(panel));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
          await tester.ensureVisible(find.text('Cuối hướng dẫn'));
          await tester.pumpAndSettle();
          final note = tester.getRect(find.text('Cuối hướng dẫn'));
          expect(note.top, greaterThanOrEqualTo(0));
          expect(note.bottom, lessThanOrEqualTo(size.height));
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byKey(panel), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'Each list shows its own instructions, navigation closes old help and viewing dispatches no requests',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final content = FixtureApi()..roles = ['admin', 'expert'];
      final ai = AiFixtureApi()..roles = ['admin', 'expert'];
      final adapter = Adapter((r) {
        final path = r.uri.path.replaceFirst('/v1/', '');
        if (path == 'admin/console/overview') {
          return jsonResponse({
            'observed_at': '2026-12-19T08:00:00Z',
            'accounts': 0,
            'locked_accounts': 0,
            'assessments': {},
            'questions': {},
            'sources': {},
            'ai_jobs': {},
            'open_reports': 0,
            'expired_ai_jobs': 0,
            'ai_average_duration_seconds': null,
          });
        }
        if (r.method == 'GET' &&
            const {
              'admin/console/accounts',
              'admin/console/reports',
              'admin/console/sources',
              'admin/console/audit',
              'admin/console/imports',
              'admin/questions',
              'admin/questions/review-queue',
            }.contains(path)) {
          return jsonResponse({'items': [], 'next_cursor': null});
        }
        return path.startsWith('admin/ai/')
            ? ai.aiRespond(r)
            : content.respond(r);
      });
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      for (final (path, title) in [
        ('/frameworks', 'Hướng dẫn khung năng lực'),
        ('/skills', 'Hướng dẫn kỹ năng'),
        ('/technologies', 'Hướng dẫn công nghệ'),
        ('/questions', 'Hướng dẫn ngân hàng câu hỏi'),
        ('/reviews', 'Hướng dẫn kiểm duyệt'),
        ('/sources', 'Hướng dẫn nguồn tri thức'),
        ('/reports', 'Hướng dẫn phản ánh câu hỏi'),
        ('/accounts', 'Hướng dẫn tài khoản và quyền'),
        ('/audit', 'Hướng dẫn nhật ký kiểm toán'),
        ('/overview/imports', 'Hướng dẫn lịch sử nhập câu hỏi'),
        ('/settings/ai/providers', 'Hướng dẫn nhà cung cấp AI'),
        ('/settings/ai/configs', 'Hướng dẫn cấu hình vận hành'),
        ('/settings/ai/indexes', 'Hướng dẫn dữ liệu tìm kiếm'),
      ]) {
        container.read(routerProvider).go(path);
        await tester.pumpAndSettle();
        // Finish parent-route transitions before measuring help interactions.
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.byKey(panel), findsNothing, reason: path);
        final reads = adapter.requests.length;
        await tester.tap(find.byKey(trigger));
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget, reason: path);
        expect(find.text('Cách sử dụng'), findsOneWidget);
        expect(find.text('Bạn cần biết'), findsOneWidget);
        expect(
          adapter.requests.length,
          reads,
          reason: '$path ${adapter.requests.map((r) => r.uri.path).toList()}',
        );
        expect(tester.takeException(), isNull, reason: path);
      }
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );
}

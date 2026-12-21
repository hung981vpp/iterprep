import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart' hide Adapter;

import '../support/fixtures.dart';

Map<String, dynamic> fixtureQuestion({
  String status = 'DRAFT',
  int version = 1,
  int revision = 1,
}) => {
  'id': 'question-$version',
  'question_key': 'question-key',
  'family_key': '00000000-0000-4000-8000-000000000001',
  'version': version,
  'revision': revision,
  'skill_id': 'skill-1',
  'skill_name': 'SQL',
  'skill_code': 'sql',
  'level': 'FRESHER',
  'technologies': ['python'],
  'stem': 'Fixture only: select alpha.',
  'review_status': status,
  'validation_status': status == 'APPROVED' ? 'VALID' : 'DRAFT',
  'origin': 'EXPERT',
  'data_scope': 'OPERATIONAL',
  'retired_at': null,
  'kind': 'CODE_SINGLE_CHOICE',
  'code_snippet': 'print("fixture")',
  'correct_option': 'A',
  'explanation': 'Fixture-only explanation, not a research-bank answer.',
  'options': [
    {'id': 'A', 'text': 'alpha'},
    {'id': 'B', 'text': 'beta'},
    {'id': 'C', 'text': 'gamma'},
    {'id': 'D', 'text': 'delta'},
  ],
  'distractor_tags': {'B': 'fixture_label'},
  'authoring_meta': {},
  'references': [
    {
      'reference_url': 'https://example.invalid/fixture',
      'title': 'Fixture source',
      'license_note': 'Fixture only',
    },
  ],
  'history': [
    {
      'id': 'question-$version',
      'version': version,
      'revision': revision,
      'review_status': status,
    },
  ],
  'reviews': [],
  'parameters': [],
};
Future<void> tapLabel(WidgetTester tester, String label) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final f = find.text(label);
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.35);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.descendant(
  of: find.widgetWithText(LabeledField, label),
  matching: find.byType(ShadInput),
);

void main() {
  testWidgets(
    'Questions filter and paginate through API and preview only behind access gate',
    (tester) async {
      final api = FixtureApi();
      final requests = <RequestOptions>[];
      final adapter = Adapter((r) {
        if (!r.uri.path.contains('/admin/questions')) return api.respond(r);
        requests.add(r);
        if (r.uri.path.endsWith('/question-1')) {
          return jsonResponse(fixtureQuestion());
        }
        return jsonResponse({
          'items': [fixtureQuestion()],
          'next_cursor': r.queryParameters['cursor'] == null
              ? 'next-question'
              : null,
        });
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/questions');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Fixture only: select alpha.'),
        findsOneWidget,
      );
      await tester.enterText(field('Tìm trong câu hỏi'), 'needle');
      await tapLabel(tester, 'Tìm kiếm');
      expect(requests.last.queryParameters['search'], 'needle');
      await tapLabel(tester, 'Trang sau');
      expect(requests.last.queryParameters['cursor'], 'next-question');
      await tapLabel(tester, 'Cấp độ: Tất cả');
      await tester.tap(find.widgetWithText(AdminChoiceOption, 'Fresher'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['level'], 'FRESHER');
      expect(requests.last.queryParameters['cursor'], isNull);
      expect(requests.last.queryParameters['search'], 'needle');
      await tapLabel(tester, 'Xem câu hỏi');
      expect(find.text('print("fixture")'), findsOneWidget);
      expect(find.textContaining('Đáp án đúng'), findsOneWidget);
      expect(find.text('Fixture source'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Review validates explicit decisions, checks and scores; approval does not create IRT',
    (tester) async {
      final api = FixtureApi();
      var q = fixtureQuestion(status: 'IN_REVIEW', revision: 2);
      var writes = 0;
      final adapter = Adapter((r) {
        if (!r.uri.path.contains('/admin/questions')) return api.respond(r);
        if (r.method == 'POST') {
          writes++;
          final body = r.data as Map;
          expect(body['expected_revision'], 2);
          expect(body['decision'], 'APPROVE');
          expect((body['rubric'] as Map)['key_confirmed'], true);
          q = fixtureQuestion(status: 'APPROVED', revision: 3);
          return jsonResponse(q);
        }
        return jsonResponse(q);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/questions/question-1');
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Lưu quyết định');
      expect(writes, 0);
      expect(find.text('Chọn quyết định và ba mức đánh giá.'), findsOneWidget);
      await dismissAdminToast(tester);
      for (final label in [
        'Phù hợp: Chưa chọn',
        'Rõ ràng: Chưa chọn',
        'Chất lượng đáp án sai: Chưa chọn',
      ]) {
        await tapLabel(tester, label);
        await tester.tap(find.widgetWithText(AdminChoiceOption, '3 / 4'));
        await tester.pumpAndSettle();
      }
      await tapLabel(tester, 'Quyết định: Chưa chọn');
      await tester.tap(find.widgetWithText(AdminChoiceOption, 'Chấp nhận'));
      await tester.pumpAndSettle();
      await tester.enterText(
        field('Nhận xét và căn cứ'),
        'Fixture only review',
      );
      await tapLabel(tester, 'Lưu quyết định');
      expect(writes, 0);
      expect(
        find.textContaining('Kiểm tra đáp án, nguồn và nhóm câu hỏi'),
        findsOneWidget,
      );
      await dismissAdminToast(tester);
      for (final label in [
        'Đã xác nhận đáp án đúng',
        'Đã đối chiếu nguồn',
        'Đã kiểm tra nhóm câu hỏi và nội dung trùng lặp',
      ]) {
        final row = find
            .ancestor(of: find.text(label), matching: find.byType(AdminSwitch))
            .first;
        final toggle = find.descendant(
          of: row,
          matching: find.byType(ShadSwitch),
        );
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      await tapLabel(tester, 'Lưu quyết định');
      expect(writes, 1);
      expect(find.text('Sửa bản nháp'), findsNothing);
      expect(
        find.textContaining('Thông số dùng để đánh giá: 0 phiên bản'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Admin without expert sees no review form and learner cannot render bank answers',
    (tester) async {
      final api = FixtureApi()..roles = ['admin'];
      final adapter = Adapter(
        (r) => r.uri.path.contains('/admin/questions')
            ? jsonResponse(fixtureQuestion(status: 'IN_REVIEW'))
            : api.respond(r),
      );
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/questions/question-1');
      await tester.pumpAndSettle();
      expect(find.text('Phiếu kiểm duyệt chuyên gia'), findsNothing);
      expect(
        find.text('Cần quyền chuyên gia để duyệt câu hỏi.'),
        findsOneWidget,
      );
      c.read(routerProvider).go('/questions/new');
      await tester.pumpAndSettle();
      expect(find.text('Lưu bản nháp'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  testWidgets(
    'Draft editor validates options, freezes a pending write and reads confirmed detail',
    (tester) async {
      final api = FixtureApi();
      final pending = Completer<void>();
      var writes = 0;
      var q = fixtureQuestion();
      final adapter = Adapter((r) async {
        if (!r.uri.path.contains('/admin/questions')) return api.respond(r);
        if (r.method == 'PUT') {
          writes++;
          await pending.future;
          final body = r.data as Map;
          q = {...q, ...body, 'revision': 2};
          return jsonResponse(q);
        }
        return jsonResponse(q);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/questions/question-1/edit');
      await tester.pumpAndSettle();
      await tester.enterText(field('Phương án B'), 'alpha');
      await tapLabel(tester, 'Lưu bản nháp');
      expect(find.text('Các phương án phải khác nhau.'), findsOneWidget);
      expect(writes, 0);
      await dismissAdminToast(tester);
      await tester.enterText(field('Phương án B'), 'beta edited');
      final button = find.text('Lưu bản nháp');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      for (var i = 0; i < 10 && writes == 0; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(writes, 1);
      expect(
        tester.widget<ShadInput>(field('Nội dung câu hỏi')).enabled,
        false,
      );
      pending.complete();
      await tester.pumpAndSettle();
      expect(
        c.read(routerProvider).routeInformationProvider.value.uri.path,
        '/questions/question-1',
      );
      expect(find.textContaining('beta edited'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(375, 812), const Size(844, 390)]) {
    testWidgets(
      'Question detail and editor remain usable at $size with large text',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final api = FixtureApi();
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: Adapter(
            (r) => r.uri.path.contains('/admin/questions')
                ? jsonResponse(fixtureQuestion())
                : api.respond(r),
          ),
        );
        c.read(routerProvider).go('/questions/question-1');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        c.read(routerProvider).go('/questions/question-1/edit');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

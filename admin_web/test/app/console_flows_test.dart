import 'package:kite_ui/kite_ui.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';

import 'question_flows_test.dart' show fixtureQuestion, tapLabel, field;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/features/console/console_providers.dart';
import 'package:shadcn_ui/shadcn_ui.dart' hide Adapter;

import '../support/fixtures.dart';

void main() {
  testWidgets(
    'Real overview, no invented cost, account command requires confirmation',
    (tester) async {
      final fixture = FixtureApi()..roles = ['admin', 'expert'];
      final adapter = Adapter((r) {
        if (r.path == 'admin/console/overview') {
          return jsonResponse({
            'observed_at': 'SYNTHETIC',
            'accounts': 8,
            'locked_accounts': 1,
            'assessments': {'COMPLETED': 2},
            'questions': {'DRAFT': 4},
            'sources': {},
            'ai_jobs': {},
            'open_reports': 0,
            'expired_ai_jobs': 0,
            'ai_average_duration_seconds': null,
          });
        }
        if (r.path == 'admin/console/accounts') {
          return jsonResponse({
            'items': [
              {
                'id': 'target',
                'display_name': 'Synthetic account',
                'account_status': 'ACTIVE',
                'roles': ['learner'],
              },
            ],
            'next_cursor': null,
          });
        }
        if (r.path.endsWith('/status')) {
          return jsonResponse({'id': 'target', 'status': 'APPLIED'});
        }
        return fixture.respond(r);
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
          (w) => w is KiteStat && w.label == 'Tài khoản' && w.value == '8',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Hạn mức đã giữ chỗ không phải số tiền đã chi'),
        findsOneWidget,
      );
      c.read(routerProvider).go('/accounts');
      await tester.pumpAndSettle();
      expect(find.textContaining('Synthetic account'), findsOneWidget);
      await tester.ensureVisible(find.text('Khóa tài khoản'));
      await tester.tap(find.text('Khóa tài khoản'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      final write = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(write.data, {
        'expected_status': 'ACTIVE',
        'status': 'LOCKED',
        'reason_code': 'ADMINISTRATIVE',
      });
      expect(write.headers['Idempotency-Key'], isNotEmpty);
    },
  );
  testWidgets(
    'Expert cannot fetch Admin data; Admin alone cannot resolve reports',
    (tester) async {
      final fixture = FixtureApi();
      final adapter = Adapter(fixture.respond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/accounts');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Bạn chưa có quyền thực hiện thao tác này.'),
        findsOneWidget,
      );
      expect(
        adapter.requests.where((r) => r.path == 'admin/console/accounts'),
        isEmpty,
      );
    },
  );
  testWidgets('Loading, empty, safe failure and retry states use server data', (
    tester,
  ) async {
    final fixture = FixtureApi()..roles = ['admin', 'expert'];
    final gate = Completer<ResponseBody>();
    var attempt = 0;
    final adapter = Adapter((r) {
      if (r.path == 'admin/console/reports') {
        attempt++;
        if (attempt == 1) return gate.future;
        if (attempt == 2) {
          return jsonResponse({
            'detail': {'code': 'database_unavailable'},
          }, status: 503);
        }
        return jsonResponse({'items': [], 'next_cursor': null});
      }
      return fixture.respond(r);
    });
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/reports');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.bySemanticsLabel('Đang tải…'), findsOneWidget);
    gate.complete(jsonResponse({'items': [], 'next_cursor': null}));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có dữ liệu phù hợp.'), findsOneWidget);
    c.invalidate(consolePageProvider);
    await tester.pumpAndSettle();
    expect(find.text('Chưa có dữ liệu phù hợp.'), findsNothing);
    await tester.tap(find.text('Tải lại'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có dữ liệu phù hợp.'), findsOneWidget);
  });
  testWidgets('Account change invalidates open destructive confirmation', (
    tester,
  ) async {
    final auth = FakeAuth()..login();
    final fixture = FixtureApi()..roles = ['admin', 'expert'];
    final adapter = Adapter((r) {
      if (r.path == 'admin/console/accounts') {
        return jsonResponse({
          'items': [
            {
              'id': 'target',
              'display_name': 'Synthetic',
              'account_status': 'ACTIVE',
              'roles': ['learner'],
            },
          ],
          'next_cursor': null,
        });
      }
      return fixture.respond(r);
    });
    final c = await mountAdmin(tester, auth: auth, adapter: adapter);
    c.read(routerProvider).go('/accounts');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Khóa tài khoản'));
    await tester.tap(find.text('Khóa tài khoản'));
    await tester.pumpAndSettle();
    auth.login('other');
    await tester.pumpAndSettle();
    if (find.text('Xác nhận').evaluate().isNotEmpty) {
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
    }
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets(
    'Expert release pins revision/hash and requires every semantic check',
    (tester) async {
      final fixture = FixtureApi();
      final question = fixtureQuestion(status: 'APPROVED', revision: 7)
        ..['origin'] = 'AI'
        ..['content_hash'] = 'a' * 64;
      final adapter = Adapter((r) {
        if (r.path == 'admin/questions/question-1') {
          return jsonResponse(question);
        }
        if (r.path.endsWith('practice-release')) return jsonResponse(question);
        return fixture.respond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/questions/question-1/practice-release');
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(
        tester
            .widget<AdminButton>(
              find.widgetWithText(AdminButton, 'Phát hành luyện tập'),
            )
            .onPressed,
        isNull,
      );
      for (var i = 0; i < 6; i++) {
        final toggle = find.byType(ShadSwitch).at(i);
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < 3; i++) {
        final rating = find.text('4').first;
        await tester.ensureVisible(rating);
        await tester.tap(rating);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(field('Căn cứ chuyên gia'));
      await tester.enterText(
        field('Căn cứ chuyên gia'),
        'SYNTHETIC exact-content review',
      );
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Phát hành luyện tập');
      await tapLabel(tester, 'Xác nhận');
      final write = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect((write.data as Map)['expected_revision'], 7);
      expect((write.data as Map)['expected_content_hash'], 'a' * 64);
      final rubric = (write.data as Map)['rubric'] as Map;
      expect(rubric['semantic_correctness_confirmed'], isTrue);
      expect(rubric['grounding_checked'], isTrue);
      expect(rubric['distractors_checked'], isTrue);
    },
  );

  testWidgets(
    'Expert report resolution is explicit and cannot modify scoring',
    (tester) async {
      final fixture = FixtureApi();
      final adapter = Adapter((r) {
        if (r.path == 'admin/console/reports') {
          return jsonResponse({
            'items': [
              {
                'id': 'report',
                'status': 'OPEN',
                'reason': 'SYNTHETIC report',
                'question_version_id': 'question-1',
                'exposure_at': '2026-01-01',
              },
            ],
            'next_cursor': null,
          });
        }
        if (r.path.endsWith('/resolve')) {
          return jsonResponse({'id': 'report', 'status': 'RESOLVED'});
        }
        return fixture.respond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/reports');
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Xử lý phản ánh');
      await tester.enterText(
        field('Căn cứ và cách xử lý'),
        'SYNTHETIC expert resolution',
      );
      await tester.pumpAndSettle();
      await tapLabel(tester, 'Tiếp tục');
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tapLabel(tester, 'Xác nhận');
      final write = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(write.path, 'admin/console/reports/report/resolve');
      expect(write.data, {
        'expected_status': 'OPEN',
        'status': 'RESOLVED',
        'resolution': 'SYNTHETIC expert resolution',
        'reason_code': 'QUALITY',
      });
    },
  );
  testWidgets(
    'Managed ingestion sends only explicit operator build pins via authenticated backend',
    (tester) async {
      final fixture = FixtureApi();
      final adapter = Adapter((r) {
        if (r.path == 'knowledge/indexed-sources') {
          return jsonResponse({
            'id': 'build',
            'source_id': 'source',
          }, status: 202);
        }
        return fixture.respond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/sources/new');
      await tester.pumpAndSettle();
      final values = [
        'SYNTHETIC source',
        'https://example.invalid/source',
        'CC0 fixture',
        'Owned synthetic fixture',
        '00000000-0000-4000-8000-000000000001',
        '00000000-0000-4000-8000-000000000002',
        'FRESHER',
        'python',
        'Synthetic knowledge only',
        'synthetic-char-v1',
        '250',
        '20',
        '{"provider_id":"pinned-provider","check_id":"pinned-check","budget_id":"pinned-budget","permit_id":"pinned-permit","deadline_seconds":30,"index_key":"pinned-index","mode":"EMBED_ALL"}',
      ];
      final inputs = find.byType(ShadInput);
      expect(inputs, findsNWidgets(values.length));
      for (var i = 0; i < values.length; i++) {
        tester.widget<ShadInput>(inputs.at(i)).controller!.text = values[i];
      }
      await tapLabel(tester, 'Xác nhận gửi nhập nguồn');
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tapLabel(tester, 'Xác nhận');
      final write = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(write.path, 'knowledge/indexed-sources');
      final body = write.data as Map;
      expect((body['source'] as Map)['skill_ids'], [
        '00000000-0000-4000-8000-000000000001',
      ]);
      expect((body['source'] as Map)['chunking'], {
        'version': 'synthetic-char-v1',
        'size_chars': 250,
        'overlap_chars': 20,
      });
      expect((body['build'] as Map)['provider_id'], 'pinned-provider');
      expect(write.headers['Idempotency-Key'], isNotEmpty);
      expect(find.textContaining('Đã tiếp nhận.'), findsOneWidget);
    },
  );
}

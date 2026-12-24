import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/core/theme/admin_theme.dart';
import 'package:iterprep_admin/features/auth/domain/admin_auth.dart';
import 'package:iterprep_admin/shared/widgets/admin_logo.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:iterprep_admin/shared/navigation/admin_detail_page.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart' show ShadDialog, ShadInput;
import 'package:material_ui/material_ui.dart';

import '../support/ai_fixtures.dart';
import '../support/fixtures.dart';
import 'question_flows_test.dart' show fixtureQuestion;

Future<void> _loadFonts() async {
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await (FontLoader('BeVietnamPro')
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf')))
      .load();
  await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
        rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
      ))
      .load();
}

Future<void> _capture(WidgetTester tester, Key key, String name) async {
  if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] != '1') return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await tester.runAsync(() async {
    final out = Directory('../output/research/admin-editor-layouts');
    await out.create(recursive: true);
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('${out.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Adapter _fullSyntheticAdapter({
  List<String> roles = const ['admin', 'expert'],
}) {
  final content = FixtureApi()..roles = roles;
  final ai = AiFixtureApi()..roles = roles;
  return Adapter((RequestOptions r) {
    final path = r.uri.path.replaceFirst('/v1/', '');
    if (path == 'me') {
      return jsonResponse({
        'id': 'user-1',
        'display_name': 'Quản trị thử nghiệm',
        'roles': roles,
      });
    }
    if (path == 'admin/console/overview') {
      return jsonResponse({
        'observed_at': '2026-12-19T08:00:00Z',
        'accounts': 12,
        'locked_accounts': 1,
        'assessments': {'COMPLETED': 9, 'IN_PROGRESS': 2},
        'questions': {'APPROVED': 42, 'IN_REVIEW': 5, 'DRAFT': 8},
        'sources': {'ACTIVE': 6, 'READY': 2},
        'ai_jobs': {'SUCCEEDED': 14, 'QUEUED': 1},
        'open_reports': 2,
        'expired_ai_jobs': 0,
        'ai_average_duration_seconds': 4.6,
      });
    }
    if (path == 'admin/console/accounts') {
      return jsonResponse({
        'items': [
          {
            'id': 'acct-001',
            'display_name': 'Chuyên gia nội dung mẫu',
            'updated_at': '2026-12-19T07:30:00Z',
            'account_status': 'ACTIVE',
            'roles': ['learner', 'expert'],
          },
          {
            'id': 'acct-002',
            'display_name': 'Tài khoản tạm khóa mẫu',
            'updated_at': '2026-12-18T10:15:00Z',
            'account_status': 'LOCKED',
            'roles': ['learner'],
          },
        ],
        'next_cursor': null,
      });
    }
    if (path == 'admin/console/reports') {
      return jsonResponse({
        'items': [
          {
            'id': 'rep-001',
            'status': 'OPEN',
            'reason': 'Phương án C cần làm rõ điều kiện biên cho SQL index.',
            'question_version_id': 'question-1',
            'exposure_at': '2026-12-18T10:30:00Z',
          },
        ],
        'next_cursor': null,
      });
    }
    if (path == 'admin/console/sources') {
      return jsonResponse({
        'items': [
          {
            'id': 'src-001',
            'title': 'Tài liệu chuẩn hóa SQL Indexing (Synthetic)',
            'status': 'ACTIVE',
            'version': 2,
            'checksum': '9f86d081884c7d659a2feaa0c55ad015',
            'license_note': 'CC0 synthetic fixture',
            'indexes': 'idx-01 / AVAILABLE / 18 đoạn',
          },
          {
            'id': 'src-002',
            'title': 'Hướng dẫn Python Asyncio (Synthetic)',
            'status': 'READY',
            'version': 1,
            'checksum': '4e07408562bedb8b60ce05c1decfe3ad',
            'license_note': 'CC0 synthetic fixture',
          },
        ],
        'next_cursor': null,
      });
    }
    if (path == 'admin/console/audit') {
      return jsonResponse({
        'items': [
          {
            'id': 'aud-001',
            'action': 'framework.publish',
            'entity_type': 'framework',
            'entity_id': 'frame-1',
            'actor_user_id': 'expert-fixture',
            'outcome': 'ALLOWED',
            'reason_code': 'QUALITY',
            'created_at': '2026-12-19T07:45:00Z',
          },
        ],
        'next_cursor': null,
      });
    }
    if (path == 'admin/console/imports') {
      return jsonResponse({
        'items': [
          {
            'id': 'imp-001',
            'package_name': 'synthetic-sql-pack',
            'package_version': '1.0.0',
            'artifact_sha256': 'e3b0c44298fc1c149afbf4c8996fb924',
            'data_class': 'SYNTHETIC',
            'item_count': 24,
            'created_at': '2026-12-18T15:00:00Z',
          },
        ],
        'next_cursor': null,
      });
    }
    if (path == 'admin/questions/question-1') {
      return jsonResponse({
        ...fixtureQuestion(status: 'IN_REVIEW', revision: 4),
        'content_hash': 'a' * 64,
        'options': [
          {'id': 'A', 'text': 'Dùng B-Tree index cho truy vấn dải giá trị'},
          {'id': 'B', 'text': 'Dùng full table scan cho mọi truy vấn'},
        ],
        'correct_option': 'A',
        'references': [
          {
            'title': 'PostgreSQL Index Notes (Synthetic)',
            'locator': 'section-2.1',
            'reference_url': 'https://example.invalid/postgres-index',
          },
        ],
      });
    }
    if (path == 'admin/questions') {
      return jsonResponse({
        'items': [
          fixtureQuestion(status: 'IN_REVIEW', revision: 4),
          {
            ...fixtureQuestion(status: 'APPROVED', revision: 2),
            'id': 'question-2',
            'stem': 'Synthetic fixture: Giải thích vì sao composite index phụ thuộc thứ tự cột.',
          },
        ],
        'next_cursor': null,
      });
    }
    if (path.startsWith('admin/ai')) return ai.aiRespond(r);
    return content.respond(r);
  });
}

void main() {
  setUpAll(_loadFonts);

  testWidgets(
    'Illustrated load failures render consistently across Admin tabs',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const key = ValueKey('load-error-capture');
      final api = FixtureApi()..roles = ['admin', 'expert'];
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: Adapter(
          (r) => r.path == 'me'
              ? api.respond(r)
              : jsonResponse({
                  'detail': {'code': 'database_unavailable'},
                }, status: 503),
        ),
        captureKey: key,
      );
      await tester.runAsync(
        () => precacheImage(
          const AssetImage(AdminLogo.asset),
          tester.element(find.byKey(key)),
        ),
      );
      for (final dark in [false, true]) {
        c
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        for (final (route, name) in [
          ('/overview', 'overview'),
          ('/frameworks', 'frameworks'),
          ('/settings/ai/providers', 'ai'),
        ]) {
          c.read(routerProvider).go(route);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('admin-error-illustration')),
            findsOneWidget,
          );
          expect(find.text('Thử lại'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await _capture(
            tester,
            key,
            'load-error-$name-${dark ? 'dark' : 'light'}',
          );
          await tester.pumpAndSettle();
        }
      }
      c.read(routerProvider).go('/overview');
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Illustrated framework empty state renders in both themes and widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const key = ValueKey('framework-empty-capture');
      for (final width in [390.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 900);
        final container = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: _fullSyntheticAdapter(),
          captureKey: key,
        );
        await tester.runAsync(
          () => precacheImage(
            const AssetImage(AdminLogo.asset),
            tester.element(find.byKey(key)),
          ),
        );
        await tester.tap(find.text('Trạng thái: Tất cả'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Đã công bố'));
        await tester.pumpAndSettle();
        for (final dark in [false, true]) {
          container
              .read(adminBrightnessProvider.notifier)
              .set(dark ? Brightness.dark : Brightness.light);
          await tester.pumpAndSettle();
          expect(find.text('Không tìm thấy khung phù hợp'), findsOneWidget);
          expect(find.text('Xóa bộ lọc'), findsNWidgets(2));
          expect(
            find.byKey(const ValueKey('admin-empty-illustration')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await _capture(
            tester,
            key,
            'framework-empty-${width.toInt()}-${dark ? 'dark' : 'light'}',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('Anchored status dropdown renders in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key = ValueKey('status-dropdown-capture');
    final container = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: _fullSyntheticAdapter(),
      captureKey: key,
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage(AdminLogo.asset),
        tester.element(find.byKey(key)),
      ),
    );
    for (final dark in [false, true]) {
      container
          .read(adminBrightnessProvider.notifier)
          .set(dark ? Brightness.dark : Brightness.light);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trạng thái: Tất cả'));
      await tester.pumpAndSettle();
      expect(find.byType(ShadDialog), findsNothing);
      expect(find.text('Hủy'), findsNothing);
      expect(tester.takeException(), isNull);
      await _capture(tester, key, 'status-dropdown-${dark ? 'dark' : 'light'}');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Command palette opens with Ctrl+K and navigates by keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key = ValueKey('stage3-command-capture');
    final container = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: _fullSyntheticAdapter(),
      captureKey: key,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-command-palette')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('admin-command-input')),
      'Nhật ký',
    );
    await tester.pumpAndSettle();
    await _capture(tester, key, 'command-palette-light');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/audit',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Quiet permission loading renders without branding in both themes',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const key = ValueKey('permission-loading-capture');
      for (final dark in [false, true]) {
        final auth = FakeAuth();
        final pending = Completer<ResponseBody>();
        final delegate = _fullSyntheticAdapter();
        final adapter = Adapter(
          (r) =>
              r.uri.path.endsWith('/me') ? pending.future : delegate.respond(r),
        );
        final container = await mountAdmin(
          tester,
          auth: auth,
          adapter: adapter,
          captureKey: key,
        );
        container
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        await tester.pumpAndSettle();
        auth.login();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        for (var i = 0; i < 20 && adapter.requests.isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(find.text('Đang kiểm tra quyền…'), findsOneWidget);
        expect(find.byType(AdminLogo), findsNothing);
        expect(find.text('Kiểm tra lại quyền'), findsNothing);
        expect(tester.takeException(), isNull);
        await _capture(
          tester,
          key,
          'permission-loading-${dark ? 'dark' : 'light'}',
        );
        pending.complete(
          jsonResponse({
            'id': 'user-1',
            'display_name': 'Fixture admin',
            'roles': ['admin'],
          }),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('Login waiting and failure toast render in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key = ValueKey('login-feedback-capture');
    for (final dark in [false, true]) {
      final auth = FakeAuth();
      final adapter = _fullSyntheticAdapter();
      final container = await mountAdmin(
        tester,
        auth: auth,
        adapter: adapter,
        captureKey: key,
      );
      await tester.runAsync(
        () => precacheImage(
          const AssetImage(AdminLogo.asset),
          tester.element(find.byKey(key)),
        ),
      );
      container
          .read(adminBrightnessProvider.notifier)
          .set(dark ? Brightness.dark : Brightness.light);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng nhập với Google'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('Đang chờ đăng nhập…'), findsOneWidget);
      expect(find.text('Đang chờ đăng nhập…'), findsNothing);
      await _capture(tester, key, 'auth-waiting-${dark ? 'dark' : 'light'}');
      auth.events.add(
        const AdminSession(
          message: 'Chưa hoàn tất đăng nhập. Vui lòng thử lại.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đang chờ đăng nhập…'), findsNothing);
      expect(
        find.text('Chưa hoàn tất đăng nhập. Vui lòng thử lại.'),
        findsOneWidget,
      );
      expect(adapter.requests, isEmpty);
      expect(tester.takeException(), isNull);
      await _capture(tester, key, 'auth-toast-${dark ? 'dark' : 'light'}');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Centered auth gate renders cleanly in light, dark and narrow', (
    tester,
  ) async {
    const key = ValueKey('stage3-login-capture');
    for (final (size, suffix) in [
      (const Size(1440, 900), 'desktop'),
      (const Size(390, 844), 'narrow'),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth(),
        adapter: _fullSyntheticAdapter(),
        captureKey: key,
      );
      for (final dark in [false, true]) {
        container
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        await tester.pumpAndSettle();
        expect(find.text('Đăng nhập'), findsOneWidget);
        expect(find.text('Đăng nhập với Google'), findsOneWidget);
        expect(find.text('Đăng nhập với GitHub'), findsNothing);
        expect(tester.takeException(), isNull);
        await _capture(
          tester,
          key,
          'auth-gate-$suffix-${dark ? 'dark' : 'light'}',
        );
      }
    }
  });

  testWidgets(
    'All nine admin workflows render cleanly in light/dark across viewports',
    (tester) async {
      const key = ValueKey('stage3-workflow-capture');
      final routes = <String, String>{
        'overview': '/overview',
        'frameworks': '/frameworks',
        'framework-detail': '/frameworks/frame-1',
        'skills': '/skills',
        'technologies': '/technologies',
        'questions': '/questions',
        'question-detail': '/questions/question-1',
        'reviews': '/reviews',
        'practice-release': '/questions/question-1/practice-release',
        'sources': '/sources',
        'source-editor': '/sources/new',
        'reports': '/reports',
        'accounts': '/accounts',
        'imports': '/overview/imports',
        'audit': '/audit',
        'ai-overview': '/settings/ai',
        'ai-providers': '/settings/ai/providers',
      };

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: _fullSyntheticAdapter(),
        captureKey: key,
      );

      for (final dark in [false, true]) {
        final mode = dark ? 'dark' : 'light';
        container
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        for (final entry in routes.entries) {
          container.read(routerProvider).go(entry.value);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '${entry.key} $mode');
          if (entry.key == 'overview') {
            expect(
              find.byWidgetPredicate(
                (w) =>
                    w is KiteStat && w.label == 'Tài khoản' && w.value == '12',
              ),
              findsOneWidget,
            );
            expect(
              find.textContaining('Chưa có số liệu chi phí thực tế'),
              findsOneWidget,
            );
          }
          await _capture(tester, key, '${entry.key}-$mode');
          if (entry.key == 'frameworks' || entry.key == 'ai-providers') {
            await tester.tap(
              find.byKey(const ValueKey('admin-page-help-trigger')),
            );
            await tester.pumpAndSettle();
            await _capture(tester, key, 'help-${entry.key}-$mode');
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('admin-page-help-panel')),
              findsNothing,
            );
          }
          if (entry.key == 'accounts') {
            await tester.tap(
              find.byKey(const ValueKey('console-row-acct-001')),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Xem chi tiết'));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('account-details-acct-001')),
              findsOneWidget,
            );
            await _capture(tester, key, 'accounts-detail-$mode');
            await tester.tap(find.text('Đóng'));
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('console-row-acct-001')),
            );
            await tester.pumpAndSettle();
            expect(find.text('Khóa tài khoản'), findsOneWidget);
            await _capture(tester, key, 'accounts-menu-$mode');
            await tester.tapAt(const Offset(900, 70));
            await tester.pumpAndSettle();
            expect(find.text('Khóa tài khoản'), findsNothing);
          }
        }
      }

      // Tablet (960x768) & narrow (390x844) + reduced motion + 1.5x text scale.
      for (final (size, tag) in [
        (const Size(960, 768), 'tablet'),
        (const Size(390, 844), 'narrow'),
      ]) {
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        container.read(adminBrightnessProvider.notifier).set(Brightness.light);
        for (final entry in {
          'overview': '/overview',
          'questions': '/questions',
          'ai-overview': '/settings/ai',
        }.entries) {
          container.read(routerProvider).go(entry.value);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$tag ${entry.key}');
          await _capture(tester, key, '$tag-${entry.key}-light');
        }
      }
    },
  );
  testWidgets(
    'Kite create/edit forms adapt without changing draft or dispatching writes',
    (tester) async {
      const key = ValueKey('kite-form-capture');
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = _fullSyntheticAdapter();
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
        captureKey: key,
      );
      for (final dark in [false, true]) {
        container
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        final mode = dark ? 'dark' : 'light';
        for (final (name, path) in [
          ('source', '/sources/new'),
          ('question', '/questions/new'),
          ('framework', '/frameworks/new'),
          ('skill', '/skills/new'),
          ('technology', '/technologies/new'),
        ]) {
          container.read(routerProvider).go(path);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name $mode');
          if (name == 'source') {
            final title = find.byKey(const ValueKey('source-field-title'));
            final scope = find.byKey(const ValueKey('source-field-skill_ids'));
            final before = tester.widget<KiteInput>(title).controller!;
            expect(
              tester.getRect(scope).left,
              greaterThan(tester.getRect(title).right),
            );
            await _capture(tester, key, 'kite-form-source-$mode');
            before.text = 'SYNTHETIC source draft';
            tester.view.physicalSize = const Size(375, 1100);
            await tester.pumpAndSettle();
            expect(tester.getRect(scope).left, tester.getRect(title).left);
            expect(tester.widget<KiteInput>(title).controller, same(before));
            expect(before.text, 'SYNTHETIC source draft');
            expect(tester.takeException(), isNull);
            tester.view.physicalSize = const Size(1440, 1200);
            await tester.pumpAndSettle();
          }
          if (name == 'framework') {
            final role = find.byKey(const ValueKey('framework-role-select'));
            final level = find.byKey(const ValueKey('framework-level-select'));
            final technology = find.byKey(
              const ValueKey('framework-technology-select'),
            );
            expect(tester.getRect(role).top, tester.getRect(level).top);
            expect(tester.getRect(level).top, tester.getRect(technology).top);
            expect(tester.getSize(role).width, greaterThan(300));
            expect(
              find.byKey(const ValueKey('admin-empty-illustration')),
              findsOneWidget,
            );
            await _capture(tester, key, 'kite-form-framework-empty-$mode');
            await tester.tap(find.text('Thêm kỹ năng vào khung'));
            await tester.pumpAndSettle();
            await tester.tap(find.widgetWithText(AdminChoiceOption, 'SQL'));
            await tester.pumpAndSettle();
            final weight = find.widgetWithText(LabeledField, 'Trọng số · SQL');
            final theta = find.widgetWithText(
              LabeledField,
              'Mức năng lực cần đạt · SQL',
            );
            final input = find.descendant(
              of: weight,
              matching: find.byType(ShadInput),
            );
            final controller = tester.widget<ShadInput>(input).controller!;
            await tester.enterText(input, '1.5');
            await tester.pumpAndSettle();
            expect(
              tester.getRect(theta).left,
              greaterThan(tester.getRect(weight).right),
            );
            await _capture(tester, key, 'kite-form-framework-skill-$mode');
            tester.view.physicalSize = const Size(375, 1100);
            await tester.pumpAndSettle();
            expect(
              tester.getRect(level).top,
              greaterThan(tester.getRect(role).bottom),
            );
            expect(tester.getRect(theta).left, tester.getRect(weight).left);
            expect(
              tester.widget<ShadInput>(input).controller,
              same(controller),
            );
            expect(controller.text, '1.5');
            expect(tester.takeException(), isNull);
            tester.view.physicalSize = const Size(1440, 1200);
            await tester.pumpAndSettle();
          }
          if (name == 'question') {
            expect(find.byType(AdminFormGrid), findsWidgets);
            await _capture(tester, key, 'kite-form-question-$mode');
          }
        }
      }
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );
  testWidgets(
    'Question detail keeps safe content and review draft across responsive layouts',
    (tester) async {
      const key = ValueKey('question-detail-capture');
      tester.view.physicalSize = const Size(1920, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final api = FixtureApi();
      final question = {
        ...fixtureQuestion(status: 'IN_REVIEW', revision: 2),
        'skill_name': 'Thiết kế API backend · Synthetic',
        'origin': 'AI',
        'data_scope': 'RESEARCH',
        'stem': 'Ví dụ synthetic: API đang được nhiều ứng dụng sử dụng. Thay đổi nào giữ tương thích với các client hiện tại?',
        'options': [
          {'id': 'A', 'text': 'Thêm một trường tùy chọn với giá trị mặc định.'},
          {'id': 'B', 'text': 'Đổi tên một trường đang được client sử dụng.'},
          {'id': 'C', 'text': 'Xóa trường bắt buộc khỏi phản hồi.'},
          {'id': 'D', 'text': 'Đổi kiểu dữ liệu của trường hiện có.'},
        ],
        'authoring_meta': {
          'explanation_distractors': {
            'B': 'Ví dụ synthetic: client vẫn đọc tên trường cũ.',
          },
        },
      };
      final adapter = Adapter(
        (r) => r.uri.path.endsWith('/admin/questions/question-1')
            ? jsonResponse(question)
            : api.respond(r),
      );
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
        captureKey: key,
      );
      container.read(routerProvider).go('/questions/question-1');
      await tester.pumpAndSettle();
      for (final dark in [false, true]) {
        container
            .read(adminBrightnessProvider.notifier)
            .set(dark ? Brightness.dark : Brightness.light);
        final mode = dark ? 'dark' : 'light';
        await tester.pumpAndSettle();
        final content = find.byKey(const ValueKey('question-detail-content'));
        final sidebar = find.byKey(const ValueKey('question-detail-sidebar'));
        final drawer = find.byType(AdminDetailDrawer);
        expect(drawer, findsOneWidget);
        expect(
          tester
              .getSize(find.byKey(const ValueKey('admin-detail-drawer')))
              .width,
          lessThanOrEqualTo(1920 * .5),
        );
        expect(tester.getRect(sidebar).left, tester.getRect(content).left);
        expect(
          tester.getRect(sidebar).top,
          greaterThanOrEqualTo(tester.getRect(content).bottom),
        );
        expect(
          tester.getRect(sidebar).right,
          closeTo(1920 - AdminSpacing.page, .1),
        );
        expect(
          find.textContaining('Câu hỏi chỉ dùng cho nghiên cứu'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Do AI soạn. Cần chuyên gia kiểm tra trước khi sử dụng.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Thông số dùng để đánh giá: 0 phiên bản'),
          findsOneWidget,
        );
        expect(find.text('Đáp án đúng'), findsOneWidget);
        expect(find.text('Hiểu nhầm dự kiến: fixture_label'), findsOneWidget);
        expect(find.text('Fixture source'), findsOneWidget);
        expect(find.text('Tạo phiên bản mới'), findsOneWidget);
        expect(find.text('Sửa bản nháp'), findsNothing);
        await _capture(tester, key, 'kite-question-detail-$mode');
        final reason = find.descendant(
          of: find.widgetWithText(LabeledField, 'Nhận xét và căn cứ'),
          matching: find.byType(ShadInput),
        );
        final controller = tester.widget<ShadInput>(reason).controller!;
        await tester.enterText(reason, 'SYNTHETIC unsaved expert review');
        tester.view.physicalSize = const Size(375, 1000);
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        await tester.pumpAndSettle();
        expect(tester.getRect(sidebar).left, tester.getRect(content).left);
        expect(
          tester.getRect(sidebar).top,
          greaterThanOrEqualTo(tester.getRect(content).bottom),
        );
        expect(tester.widget<ShadInput>(reason).controller, same(controller));
        expect(controller.text, 'SYNTHETIC unsaved expert review');
        expect(tester.takeException(), isNull);
        tester.view.physicalSize = const Size(1920, 1200);
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.pumpAndSettle();
        expect(tester.widget<ShadInput>(reason).controller, same(controller));
        Scrollable.of(tester.element(find.text('Nội dung câu hỏi'))).position
            .jumpTo(0);
        await tester.pumpAndSettle();
      }
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/app/router.dart';
import 'package:iterprep_admin/core/theme/admin_theme.dart';
import 'package:iterprep_admin/features/ai_settings/presentation/ai_editor_screen.dart';
import 'package:iterprep_admin/features/ai_settings/presentation/ai_provider_detail.dart';
import 'package:iterprep_admin/features/ai_settings/ai_settings_providers.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';
import 'package:iterprep_admin/shared/navigation/admin_detail_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart' hide Adapter;

import '../support/ai_fixtures.dart';
import '../support/fixtures.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    final loader = FontLoader('GoogleSans')
      ..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'));
    await loader.load();
    final icons = FontLoader('packages/lucide_icons_flutter/Lucide')
      ..addFont(
        rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
      );
    await icons.load();
  });
  for (final state in ['bound', 'unavailable', 'mismatched']) {
    testWidgets(
      'AI overview preserves current state and guarded navigation: $state',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = AiFixtureApi();
        final adapter = Adapter((r) {
          if (r.path == 'admin/ai/operation-configs/current') {
            if (state == 'unavailable') {
              return jsonResponse({
                'detail': {'code': 'configuration_database_unavailable'},
              }, status: 503);
            }
            return jsonResponse(
              envelope({'current': configJson, 'state': 'ACTIVE'}),
            );
          }
          if (state == 'mismatched' && r.path == 'admin/ai/readiness') {
            return jsonResponse(
              envelope({
                'snapshot_ref': {
                  'policy_epoch': 9,
                  'operation_epoch': 2,
                  'catalog_epoch': 3,
                },
                'control_plane_ready': false,
                'blockers': ['LIVE_VERIFICATION_REQUIRED'],
                'gates': [],
              }),
            );
          }
          return api.aiRespond(r);
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/settings/ai');
        await tester.pumpAndSettle();
        if (state == 'unavailable') {
          expect(find.text('Chưa tải được'), findsNWidgets(2));
          expect(find.text('Chưa gắn dịch vụ'), findsNothing);
          expect(find.text('Chưa thiết lập'), findsNothing);
        } else {
          expect(find.text('Đã gắn dịch vụ'), findsOneWidget);
          expect(find.text('Chưa gắn dịch vụ'), findsOneWidget);
          // A binding is not proof of verification or live readiness.
          expect(find.text('Đã xác minh'), findsNothing);
          if (state == 'mismatched') {
            expect(
              find.textContaining('các thời điểm khác nhau'),
              findsOneWidget,
            );
          }
          final card = find.byKey(
            const ValueKey('ai-overview-service-GENERATION'),
          );
          await tester.tap(
            find.descendant(of: card, matching: find.text('Quản lý')),
          );
          await tester.pumpAndSettle();
          final uri = c
              .read(routerProvider)
              .routerDelegate
              .currentConfiguration
              .uri;
          expect(uri.path, '/settings/ai/providers');
          expect(uri.queryParameters['purpose'], 'GENERATION');
        }
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final change in [
    'none',
    'cancel',
    'account',
    'logout',
    'same-user-session',
  ]) {
    testWidgets('Job cancel confirmation is bound to session: $change', (
      tester,
    ) async {
      final auth = FakeAuth()..login();
      final api = AiFixtureApi();
      final adapter = Adapter((r) {
        if (r.method == 'GET' && r.path == 'admin/ai/jobs/$jId') {
          return jsonResponse(
            envelope({
              'job': {'id': jId, 'status': 'QUEUED'},
            }),
          );
        }
        return api.aiRespond(r);
      });
      final c = await mountAdmin(tester, auth: auth, adapter: adapter);
      c.read(routerProvider).go('/settings/ai/jobs/$jId');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Hủy tác vụ'));
      await tester.tap(find.text('Hủy tác vụ'));
      await tester.pumpAndSettle();
      expect(find.text('Hủy tác vụ?'), findsOneWidget);
      if (change == 'account') auth.login('user-2');
      if (change == 'logout') await auth.signOut();
      if (change == 'same-user-session') auth.login('user-1');
      await tester.pumpAndSettle();
      // Some auth transitions remove the route/dialog entirely. If it survives,
      // confirming it must never authorize a write in the new session.
      final confirm = find.text(change == 'cancel' ? 'Hủy' : 'Xác nhận');
      if (confirm.evaluate().isNotEmpty) {
        await tester.tap(confirm);
        await tester.pumpAndSettle();
      }
      final writes = adapter.requests.where((r) => r.method != 'GET').toList();
      if (change == 'none') {
        expect(writes, hasLength(1));
        expect(writes.single.path, 'admin/ai/jobs/$jId/cancel');
        expect(writes.single.data, {'reason': 'ADMIN_CANCEL_TEST'});
        expect(writes.single.headers['Idempotency-Key'], isNotEmpty);
      } else {
        expect(writes, isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Expert is denied before any AI API read', (tester) async {
    final api = AiFixtureApi()..roles = ['expert'];
    final adapter = Adapter(api.aiRespond);
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/settings/ai');
    await tester.pumpAndSettle();
    expect(find.textContaining('Chỉ quản trị viên'), findsOneWidget);
    expect(
      adapter.requests.where((r) => r.path.startsWith('admin/ai')),
      isEmpty,
    );
  });
  for (final choice in ['confirm', 'cancel', 'new-session']) {
    testWidgets(
      'Guarded TEST activation requires fresh impact and session: $choice',
      (tester) async {
        final auth = FakeAuth()..login();
        final api = AiFixtureApi();
        final adapter = Adapter((r) {
          if (r.method == 'GET' &&
              r.path == 'admin/ai/operation-configs/$cId') {
            return jsonResponse(
              envelope({
                'configuration': {
                  ...configJson,
                  'usable_for_v2': true,
                  'data_scope': 'TEST',
                  'blockers': [],
                },
              }),
            );
          }
          if (r.method == 'POST' && r.path.endsWith('/activate')) {
            return jsonResponse({'id': cId, 'status': 'ACTIVE'});
          }
          return api.aiRespond(r);
        });
        final c = await mountAdmin(tester, auth: auth, adapter: adapter);
        c.read(routerProvider).go('/settings/ai/configs/$cId');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Kích hoạt cấu hình'));
        await tester.tap(find.text('Kích hoạt cấu hình'));
        await tester.pumpAndSettle();
        expect(find.text('Kích hoạt khi đủ điều kiện'), findsOneWidget);
        expect(adapter.requests.any((r) => r.method == 'POST'), isFalse);
        if (choice == 'new-session') {
          auth.login();
          await tester.pumpAndSettle();
        }
        final button = find.text(choice == 'cancel' ? 'Hủy' : 'Xác nhận');
        if (button.evaluate().isNotEmpty) await tester.tap(button);
        await tester.pumpAndSettle();
        final writes = adapter.requests
            .where((r) => r.method == 'POST')
            .toList();
        if (choice == 'confirm') {
          expect(writes, hasLength(1));
          expect(
            writes.single.path,
            'admin/ai/operation-configs/$cId/activate',
          );
          expect(writes.single.headers['If-Match'], 'operation-head:2');
        } else {
          expect(writes, isEmpty);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final size in [
    const Size(375, 812),
    const Size(812, 375),
    const Size(768, 1024),
    const Size(1440, 1000),
  ]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'AI routes fit $size $brightness at text scale 1.5 without fake readiness',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 1.5;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          final api = AiFixtureApi();
          final adapter = Adapter(api.aiRespond);
          final c = await mountAdmin(
            tester,
            auth: FakeAuth()..login(),
            adapter: adapter,
          );
          c.read(adminBrightnessProvider.notifier).set(brightness);
          for (final route in [
            '/settings/ai',
            '/settings/ai/providers',
            '/settings/ai/providers/new',
            '/settings/ai/providers/$pId',
            '/settings/ai/configs',
            '/settings/ai/configs/$cId',
            '/settings/ai/indexes',
            '/settings/ai/indexes/$iId',
            '/settings/ai/jobs',
            '/settings/ai/jobs/$jId',
            '/settings/ai/builds/$jId',
            '/settings/ai/reindex',
          ]) {
            c.read(routerProvider).go(route);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: route);
            final drawer = find.byType(AdminDetailDrawer);
            final warning = find.textContaining(
              route == '/settings/ai/providers/$pId'
                  ? 'Cần hoàn tất kiểm tra trước khi dùng trong ứng dụng.'
                  : 'Cần xác minh đầy đủ trước khi kích hoạt',
            );
            expect(
              drawer.evaluate().isEmpty
                  ? warning
                  : find.descendant(of: drawer, matching: warning),
              findsOneWidget,
            );
          }
          expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
          expect(
            adapter.requests.every((r) => r.uri.host == 'api.example.test'),
            isTrue,
          );
        },
      );
    }
  }
  testWidgets(
    'Stored keys stay masked, synthetic results never show verified live',
    (tester) async {
      final api = AiFixtureApi();
      final adapter = Adapter(api.aiRespond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/$pId');
      await tester.pumpAndSettle();
      expect(find.textContaining('••••••••'), findsOneWidget);
      expect(find.text('Đã lưu kết nối'), findsOneWidget);
      expect(find.text('Đã xác minh dịch vụ'), findsNothing);
      c.read(routerProvider).go('/settings/ai/jobs/$jId');
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Chỉ kiểm tra bằng dữ liệu mô phỏng, chưa xác nhận dịch vụ thật',
        ),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );
  for (final width in [800.0, 1440.0]) {
    testWidgets(
      'Loading, unavailable and retry are distinct from an empty list at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = AiFixtureApi()..pending = Completer<void>();
        final adapter = Adapter(api.aiRespond);
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/settings/ai/providers');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.bySemanticsLabel('Đang tải danh sách…'), findsOneWidget);
        expect(
          tester.widget<AdminSkeleton>(find.byType(AdminSkeleton)).layout,
          width >= 1440 ? AdminSkeletonLayout.table : AdminSkeletonLayout.cards,
        );
        api.aiStatus = 503;
        api.pending!.complete();
        api.pending = null;
        await tester.pumpAndSettle();
        expect(find.text('Dịch vụ cấu hình chưa khả dụng.'), findsOneWidget);
        expect(
          find.textContaining('SYNTHETIC_SECRET_REFLECTION'),
          findsNothing,
        );
        api.aiStatus = null;
        api.empty = true;
        await tester.ensureVisible(find.text('Thử lại'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Chưa có bản ghi phù hợp'), findsOneWidget);
      },
    );
  }
  testWidgets('Secrets are obscured and cleared when identity changes', (
    tester,
  ) async {
    final auth = FakeAuth()..login();
    final api = AiFixtureApi();
    final c = await mountAdmin(
      tester,
      auth: auth,
      adapter: Adapter(api.aiRespond),
    );
    c.read(routerProvider).go('/settings/ai/providers/new');
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('ai-field-bearer'));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'SYNTHETIC_CANARY_ONLY');
    expect(tester.widget<ShadInput>(field).obscureText, isTrue);
    final controller = tester.widget<ShadInput>(field).controller!;
    await auth.signOut();
    await tester.pumpAndSettle();
    // Disposal or identity listener clears the existing controller before dropping it.
    expect(controller.text, isEmpty);
    expect(find.byType(AiEditorScreen), findsNothing);
  });
  testWidgets('Provider basics stay empty and survive advanced disclosure', (
    tester,
  ) async {
    final api = AiFixtureApi();
    final adapter = Adapter(api.aiRespond);
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/settings/ai/providers/new');
    await tester.pumpAndSettle();
    expect(find.byType(ShadInput), findsNWidgets(3));
    for (final key in ['base_url', 'model', 'bearer']) {
      expect(
        tester
            .widget<ShadInput>(find.byKey(ValueKey('ai-field-$key')))
            .controller!
            .text,
        isEmpty,
      );
    }
    final bearer = find.byKey(const ValueKey('ai-field-bearer'));
    await tester.ensureVisible(bearer);
    await tester.enterText(bearer, 'SYNTHETIC_DISCLOSURE_ONLY');
    final controller = tester.widget<ShadInput>(bearer).controller!;
    final advanced = find.text('Thiết lập nâng cao');
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.text('Giao thức và xác thực'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-field-security_id')), findsNothing);
    expect(
      find.byKey(const ValueKey('ai-field-connect_seconds')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('ai-field-vendor')), findsNothing);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.byType(ShadInput), findsNWidgets(3));
    expect(controller.text, 'SYNTHETIC_DISCLOSURE_ONLY');
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Model options load after debounce, search, select and allow manual entry',
    (tester) async {
      final api = AiFixtureApi()..providerPolicyReady = true;
      final adapter = Adapter(api.aiRespond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/new');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-field-base_url')),
        'https://provider.example/v1',
      );
      final bearer = find.byKey(const ValueKey('ai-field-bearer'));
      await tester.ensureVisible(bearer);
      await tester.enterText(bearer, 'SYNTHETIC_FIRST');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(bearer, 'SYNTHETIC_FINAL');
      await tester.pump(const Duration(milliseconds: 799));
      expect(
        adapter.requests.where((r) => r.path.endsWith('models/discover')),
        isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 2));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.where((r) => r.path.endsWith('models/discover')),
        hasLength(1),
      );
      final options = find.byKey(const ValueKey('ai-model-options'));
      await tester.ensureVisible(options);
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-model-search')),
        'luna',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ai-model-option-cx/gpt-5.6-luna(max)')),
      );
      await tester.pumpAndSettle();
      final model = find.byKey(const ValueKey('ai-field-model'));
      expect(
        tester.widget<ShadInput>(model).controller!.text,
        'cx/gpt-5.6-luna(max)',
      );
      await tester.enterText(model, 'SYNTHETIC-manual');
      expect(
        tester.widget<ShadInput>(model).controller!.text,
        'SYNTHETIC-manual',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Model-list auth failure leaves manual entry available without reflecting the key',
    (tester) async {
      final api = AiFixtureApi()..providerPolicyReady = true;
      final adapter = Adapter(
        (r) => r.path.endsWith('models/discover')
            ? jsonResponse({
                'detail': {
                  'code': 'provider_auth',
                  'raw': 'SYNTHETIC_SECRET_REFLECTION',
                },
              }, status: 502)
            : api.aiRespond(r),
      );
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/new');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-field-base_url')),
        'https://provider.example/v1',
      );
      final bearer = find.byKey(const ValueKey('ai-field-bearer'));
      await tester.ensureVisible(bearer);
      await tester.enterText(bearer, 'SYNTHETIC_KEY');
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('API chưa chấp nhận khóa này'),
        findsOneWidget,
      );
      expect(find.textContaining('SYNTHETIC_SECRET_REFLECTION'), findsNothing);
      expect(
        tester
            .widget<ShadInput>(find.byKey(const ValueKey('ai-field-model')))
            .enabled,
        isTrue,
      );
      expect(c.read(aiModelCatalogProvider).models, isEmpty);
    },
  );
  for (final change in ['url', 'logout']) {
    testWidgets('Late model list is discarded after $change', (tester) async {
      final auth = FakeAuth()..login();
      final api = AiFixtureApi()..providerPolicyReady = true;
      final pending = Completer<ResponseBody>();
      final adapter = Adapter(
        (r) => r.path.endsWith('models/discover')
            ? pending.future
            : api.aiRespond(r),
      );
      final c = await mountAdmin(tester, auth: auth, adapter: adapter);
      c.read(routerProvider).go('/settings/ai/providers/new');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-field-base_url')),
        'https://provider.example/v1',
      );
      final bearer = find.byKey(const ValueKey('ai-field-bearer'));
      await tester.ensureVisible(bearer);
      await tester.enterText(bearer, 'SYNTHETIC_KEY');
      await tester.pump(const Duration(milliseconds: 801));
      await tester.pump();
      expect(c.read(aiModelCatalogProvider).loading, isTrue);
      if (change == 'logout') {
        await auth.signOut();
      } else {
        await tester.enterText(
          find.byKey(const ValueKey('ai-field-base_url')),
          '',
        );
      }
      await tester.pump();
      pending.complete(
        jsonResponse({
          'models': ['SYNTHETIC_OLD_MODEL'],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC_OLD_MODEL'), findsNothing);
      if (change == 'url') {
        expect(c.read(aiModelCatalogProvider).models, isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Missing server configuration is explained without manual fields or writes',
    (tester) async {
      final api = AiFixtureApi();
      final adapter = Adapter(api.aiRespond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/new');
      await tester.pumpAndSettle();
      for (final e in {
        'base_url': 'https://synthetic-provider.example/v1',
        'model': 'SYNTHETIC-generation',
        'bearer': 'SYNTHETIC_WRITE_ONLY',
      }.entries) {
        final f = find.byKey(ValueKey('ai-field-${e.key}'));
        await tester.ensureVisible(f);
        await tester.enterText(f, e.value);
      }
      await tester.ensureVisible(find.text('Lưu kết nối'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AdminButton>(
              find.widgetWithText(AdminButton, 'Lưu kết nối'),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.textContaining('Máy chủ chưa thiết lập kết nối AI.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ai-field-security_id')), findsNothing);
      api.providerPolicyReady = true;
      await tester.ensureVisible(find.text('Tải lại cấu hình'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tải lại cấu hình'));
      await tester.pumpAndSettle();
      expect(
        find.text('Quy tắc và giới hạn được lấy từ máy chủ.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<AdminButton>(
              find.widgetWithText(AdminButton, 'Lưu kết nối'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        adapter.requests.where(
          (r) => r.method == 'POST' && r.path.endsWith('provider-versions'),
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Sensitive retirement requires impact and explicit confirmation',
    (tester) async {
      final api = AiFixtureApi();
      final adapter = Adapter(api.aiRespond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/$pId');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-provider-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ngừng dùng dịch vụ AI'));
      await tester.pumpAndSettle();
      expect(find.byType(ShadDialog), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );
  testWidgets(
    'Provider detail keeps technical codes and operator controls collapsed',
    (tester) async {
      final api = AiFixtureApi();
      final adapter = Adapter(api.aiRespond);
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/$pId');
      await tester.pumpAndSettle();
      final panel = find.byType(AiProviderDetail);
      expect(
        find.descendant(of: panel, matching: find.text('Kết nối AI')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('SYNTHETIC-generation')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Đã lưu kết nối')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Mã khóa truy cập')),
        findsNothing,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Yêu cầu kiểm tra')),
        findsNothing,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Tra cứu tác vụ')),
        findsNothing,
      );
      expect(
        adapter.requests.where((r) => r.path.endsWith('test-readiness')),
        isEmpty,
      );
      await tester.ensureVisible(find.text('Thông tin kỹ thuật'));
      await tester.tap(find.text('Thông tin kỹ thuật'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: panel, matching: find.text('Mã khóa truy cập')),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );
  testWidgets(
    'Saving a connection is one write with no extra confirmation or activation',
    (tester) async {
      final api = AiFixtureApi()..providerPolicyReady = true;
      final writes = <String>[];
      final adapter = Adapter((r) {
        if (r.method == 'POST' && !r.path.endsWith('models/discover')) {
          writes.add(r.path);
        }
        return api.aiRespond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/new');
      await tester.pumpAndSettle();
      for (final e in {
        'base_url': 'https://provider.example/v1',
        'model': 'cx/gpt-5.6-luna(max)',
        'bearer': 'SYNTHETIC_KEY',
      }.entries) {
        final field = find.byKey(ValueKey('ai-field-${e.key}'));
        await tester.ensureVisible(field);
        await tester.enterText(field, e.value);
      }
      await tester.ensureVisible(find.text('Lưu kết nối'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu kết nối'));
      await tester.pumpAndSettle();
      expect(writes, ['admin/ai/provider-versions']);
      expect(find.byType(ShadDialog), findsNothing);
      expect(find.byType(AiProviderDetail), findsOneWidget);
      expect(
        c.read(routerProvider).routerDelegate.currentConfiguration.uri.path,
        '/settings/ai/providers/$pId',
      );
    },
  );
  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'Compact provider detail fits a half-width drawer in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = AiFixtureApi();
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: Adapter(api.aiRespond),
        );
        c.read(adminBrightnessProvider.notifier).set(brightness);
        c.read(routerProvider).go('/settings/ai/providers/$pId');
        await tester.pumpAndSettle();
        expect(
          tester
              .getSize(find.byKey(const ValueKey('admin-detail-drawer')))
              .width,
          lessThanOrEqualTo(187.5),
        );
        expect(find.byType(AiProviderDetail), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Operation draft form submits exact source and never activates', (
    tester,
  ) async {
    final api = AiFixtureApi();
    final writes = <Map<String, dynamic>>[];
    final adapter = Adapter((r) {
      if (r.method == 'POST') {
        writes.add(jsonDecode(jsonEncode(r.data)) as Map<String, dynamic>);
      }
      return api.aiRespond(r);
    });
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/settings/ai/configs/new');
    await tester.pumpAndSettle();
    final source = find.byKey(const ValueKey('ai-field-source_id'));
    await tester.ensureVisible(source);
    await tester.pumpAndSettle();
    await tester.enterText(source, cId);
    await tester.ensureVisible(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Xác nhận').last);
    await tester.pumpAndSettle();
    expect(writes, [
      {'source_id': cId, 'reason': 'ADMIN_CONFIG_DRAFT'},
    ]);
    expect(
      adapter.requests.where((r) => r.path.endsWith('/activate')),
      isEmpty,
    );
    expect(find.text('Phiên bản vận hành'), findsWidgets);
  });
  testWidgets(
    'Provider test requires exact permit and an explicit cost-aware confirmation',
    (tester) async {
      final api = AiFixtureApi();
      final writes = <Map<String, dynamic>>[];
      final adapter = Adapter((r) {
        if (r.method == 'POST') {
          writes.add(jsonDecode(jsonEncode(r.data)) as Map<String, dynamic>);
        }
        return api.aiRespond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/$pId');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Kiểm tra và vận hành nâng cao'));
      await tester.tap(find.text('Kiểm tra và vận hành nâng cao'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Yêu cầu kiểm tra'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yêu cầu kiểm tra'));
      await tester.pumpAndSettle();
      final choice = find.byKey(const ValueKey('ai-choice-probe_kind'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: choice, matching: find.byType(Text)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tạo lộ trình học'));
      await tester.pumpAndSettle();
      for (final e in {
        'budget_policy_id': cId,
        'permit_id': jId,
        'reservation_units': '1',
        'deadline_seconds': '30',
      }.entries) {
        final field = find.byKey(ValueKey('ai-field-${e.key}'));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, e.value);
      }
      await tester.ensureVisible(find.text('Gửi yêu cầu kiểm tra'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi yêu cầu kiểm tra'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(
        find.textContaining('giữ chỗ hạn mức và áp dụng thời hạn'),
        findsOneWidget,
      );
      await tester.tap(find.text('Xác nhận').last);
      await tester.pumpAndSettle();
      expect(writes.single, {
        'probe_kind': 'PLAN',
        'budget_policy_id': cId,
        'permit_id': jId,
        'reservation_units': 1,
        'deadline_seconds': 30,
        'reason': 'ADMIN_EXPLICIT_PROVIDER_TEST',
      });
      expect(
        find.textContaining(
          'Chỉ kiểm tra bằng dữ liệu mô phỏng, chưa xác nhận dịch vụ thật',
        ),
        findsOneWidget,
      );
      expect(
        adapter.requests.every((r) => r.uri.host == 'api.example.test'),
        isTrue,
      );
    },
  );
  testWidgets(
    'COPY_ONLY preview binds corpus hash and must be recomputed after edits',
    (tester) async {
      final api = AiFixtureApi();
      final writes = <Map<String, dynamic>>[];
      final adapter = Adapter((r) {
        if (r.method == 'POST') {
          writes.add(jsonDecode(jsonEncode(r.data)) as Map<String, dynamic>);
        }
        return api.aiRespond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/reindex');
      await tester.pumpAndSettle();
      for (final e in {
        'source_ids': sId,
        'provider_id': pId,
        'check_id': jId,
        'budget_id': cId,
        'permit_id': jId,
        'deadline_seconds': '30',
        'reuse_index_id': iId,
      }.entries) {
        final field = find.byKey(ValueKey('ai-field-${e.key}'));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, e.value);
      }
      final choice = find.byKey(const ValueKey('ai-choice-mode'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: choice, matching: find.byType(Text)).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Chỉ dùng lại dữ liệu đã xác minh (không gọi dịch vụ AI)'),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Xem trước tập tài liệu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem trước tập tài liệu'));
      await tester.pumpAndSettle();
      expect(find.text('Tập tài liệu đã xem trước'), findsOneWidget);
      expect(writes.single.containsKey('expected_corpus_sha256'), isFalse);
      final deadline = find.byKey(const ValueKey('ai-field-deadline_seconds'));
      await tester.ensureVisible(deadline);
      await tester.pumpAndSettle();
      await tester.enterText(deadline, '29');
      await tester.pump();
      expect(find.text('Tập tài liệu đã xem trước'), findsNothing);
      await tester.ensureVisible(find.text('Xem trước tập tài liệu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem trước tập tài liệu'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận').last);
      await tester.pumpAndSettle();
      expect(writes.last['expected_corpus_sha256'], hash);
      expect(writes.last['mode'], 'COPY_ONLY');
      expect(writes.last['source_ids'], [sId]);
      expect(writes.last['deadline_seconds'], 29);
      expect(
        adapter.requests.any((r) => r.uri.host != 'api.example.test'),
        isFalse,
      );
    },
  );
  for (final logoutDuringWrite in [false, true]) {
    testWidgets(
      'Provider creation clears secrets after failure or late logout: $logoutDuringWrite',
      (tester) async {
        final api = AiFixtureApi()..providerPolicyReady = true;
        final auth = FakeAuth()..login();
        final pending = Completer<ResponseBody>();
        final writes = <Map<String, dynamic>>[];
        final adapter = Adapter((r) {
          if (r.method == 'POST' && r.path.endsWith('provider-versions')) {
            writes.add(jsonDecode(jsonEncode(r.data)) as Map<String, dynamic>);
            if (logoutDuringWrite) return pending.future;
            return jsonResponse({
              'detail': {
                'code': 'invalid_configuration_request',
                'raw': 'SYNTHETIC_SECRET_REFLECTION',
              },
            }, status: 422);
          }
          return api.aiRespond(r);
        });
        final c = await mountAdmin(tester, auth: auth, adapter: adapter);
        c.read(routerProvider).go('/settings/ai/providers/new');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Thiết lập nâng cao'));
        await tester.tap(find.text('Thiết lập nâng cao'));
        await tester.pumpAndSettle();
        for (final e in {
          'base_url': 'https://synthetic-provider.example/v1',
          'model': 'SYNTHETIC-generation',
          'bearer': 'SYNTHETIC_WRITE_ONLY',
        }.entries) {
          final f = find.byKey(ValueKey('ai-field-${e.key}'));
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.enterText(f, e.value);
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        for (final e in {'adapter': 'Responses API'}.entries) {
          final f = find.byKey(ValueKey('ai-choice-${e.key}'));
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(of: f, matching: find.byType(Text)).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(e.value));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Lưu kết nối'));
        await tester.pumpAndSettle();
        expect(writes, isEmpty);
        final secretController = tester
            .widget<ShadInput>(find.byKey(const ValueKey('ai-field-bearer')))
            .controller!;
        await tester.tap(find.text('Lưu kết nối'));
        if (logoutDuringWrite) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(writes.length, 1);
          await auth.signOut();
          pending.complete(
            jsonResponse({
              'detail': {'code': 'invalid_configuration_request'},
            }, status: 422),
          );
        }
        await tester.pumpAndSettle();
        expect(find.byType(ShadDialog), findsNothing);
        expect(writes.single['credential'], {
          'mode': 'replace',
          'bearer': 'SYNTHETIC_WRITE_ONLY',
          'vendor': null,
        });
        expect(writes.single['limits']['connect_seconds'], isA<double>());
        expect(writes.single['security_policy_ref'], {
          'id': sId,
          'version': 1,
          'sha256': hash,
          'environment': 'test_ui',
        });
        expect(writes.single['purpose'], 'GENERATION');
        expect(writes.single.containsKey('chat_token_parameter'), isFalse);
        final field = find.byKey(const ValueKey('ai-field-bearer'));
        expect(secretController.text, isEmpty);
        if (logoutDuringWrite) {
          expect(field, findsNothing);
        }
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining('SYNTHETIC_SECRET_REFLECTION'),
          findsNothing,
        );
        expect(
          adapter.requests.where((r) => r.uri.host != 'api.example.test'),
          isEmpty,
        );
      },
    );
  }
  testWidgets(
    'Form saves then checks with no technical inputs or second confirmation',
    (tester) async {
      final api = AiFixtureApi()..providerPolicyReady = true;
      final writes = <String>[];
      final adapter = Adapter((r) {
        if (r.method == 'POST' && !r.path.endsWith('models/discover')) {
          writes.add(r.path);
        }
        if (r.path.endsWith('/check-and-enable') ||
            r.path.endsWith('/connection-setups/$jId')) {
          return jsonResponse({
            'id': jId,
            'provider_id': pId,
            'status': 'FAILED',
            'phase': 'DONE',
            'result_code': 'setup_application_config_missing',
            'active_config_id': null,
          }, status: r.method == 'POST' ? 202 : 200);
        }
        return api.aiRespond(r);
      });
      final c = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      c.read(routerProvider).go('/settings/ai/providers/new');
      await tester.pumpAndSettle();
      for (final e in {
        'base_url': 'https://provider.example/v1',
        'model': 'SYNTHETIC-generation',
        'bearer': 'SYNTHETIC_KEY',
      }.entries) {
        final field = find.byKey(ValueKey('ai-field-${e.key}'));
        await tester.ensureVisible(field);
        await tester.enterText(field, e.value);
      }
      await tester.ensureVisible(find.text('Kiểm tra và bật'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiểm tra và bật'));
      await tester.pumpAndSettle();
      expect(writes, [
        'admin/ai/provider-versions',
        'admin/ai/provider-versions/$pId/check-and-enable',
      ]);
      expect(find.byType(ShadDialog), findsNothing);
      expect(find.byType(AiProviderDetail), findsOneWidget);
      expect(
        find.textContaining('Máy chủ chưa có đủ cấu hình AI'),
        findsWidgets,
      );
      expect(find.text('Đang dùng trong ứng dụng'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Logout discards an in-flight setup response and never starts polling',
    (tester) async {
      final api = AiFixtureApi();
      final auth = FakeAuth()..login();
      final pending = Completer<ResponseBody>();
      var polls = 0;
      final adapter = Adapter((r) {
        if (r.path.endsWith('/check-and-enable')) return pending.future;
        if (r.path.contains('/connection-setups/')) polls++;
        return api.aiRespond(r);
      });
      final c = await mountAdmin(tester, auth: auth, adapter: adapter);
      c.read(routerProvider).go('/settings/ai/providers/$pId');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiểm tra và bật'));
      await tester.pump();
      await auth.signOut();
      await tester.pumpAndSettle();
      pending.complete(
        jsonResponse({
          'id': jId,
          'provider_id': pId,
          'status': 'RUNNING',
          'phase': 'TESTING',
          'result_code': null,
          'active_config_id': null,
        }, status: 202),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(polls, 0);
      expect(find.text('Đang kiểm tra API…'), findsNothing);
      expect(find.text('Đang dùng trong ứng dụng'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final succeeds in [true, false]) {
    testWidgets(
      'One click polls without extra POSTs; fixture success=$succeeds',
      (tester) async {
        final api = AiFixtureApi();
        var complete = false;
        var posts = 0;
        var polls = 0;
        Map<String, dynamic> result() => {
          'id': jId,
          'provider_id': pId,
          'status': complete ? (succeeds ? 'SUCCEEDED' : 'FAILED') : 'RUNNING',
          'phase': complete ? 'DONE' : 'TESTING',
          'result_code': complete
              ? (succeeds
                    ? 'setup_enabled'
                    : 'setup_test_authorization_missing')
              : null,
          'active_config_id': complete && succeeds ? cId : null,
        };
        final adapter = Adapter((r) {
          if (r.path.endsWith('/check-and-enable')) {
            posts++;
            expect(r.data, isEmpty);
            expect(r.headers['Idempotency-Key'], isNotEmpty);
            return jsonResponse(result(), status: 202);
          }
          if (r.path.endsWith('/connection-setups/$jId')) {
            polls++;
            expect(r.method, 'GET');
            return jsonResponse(result());
          }
          if (r.path.endsWith('/provider-versions/$pId')) {
            return jsonResponse(
              envelope({
                'provider': {
                  ...providerJson,
                  'enabled_for_app': complete && succeeds,
                },
              }),
            );
          }
          return api.aiRespond(r);
        });
        final c = await mountAdmin(
          tester,
          auth: FakeAuth()..login(),
          adapter: adapter,
        );
        c.read(routerProvider).go('/settings/ai/providers/$pId');
        await tester.pumpAndSettle();
        expect(posts, 0);
        await tester.tap(find.text('Kiểm tra và bật'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Đang kiểm tra API…'), findsOneWidget);
        expect(find.text('Đang dùng trong ứng dụng'), findsNothing);
        expect(posts, 1);
        complete = true;
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(polls, 1);
        expect(posts, 1);
        if (succeeds) {
          expect(find.text('Đang dùng trong ứng dụng'), findsOneWidget);
        } else {
          expect(
            find.textContaining('Máy chủ chưa được cấp hạn mức'),
            findsWidgets,
          );
          expect(find.text('Đang dùng trong ứng dụng'), findsNothing);
        }
        await tester.pump(const Duration(seconds: 5));
        expect(polls, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Closing the provider drawer stops polling', (tester) async {
    final api = AiFixtureApi();
    var polls = 0;
    final adapter = Adapter((r) {
      if (r.path.endsWith('/connection-setups/$jId')) {
        polls++;
        return jsonResponse({
          'id': jId,
          'provider_id': pId,
          'status': 'RUNNING',
          'phase': 'TESTING',
          'result_code': null,
          'active_config_id': null,
        });
      }
      return api.aiRespond(r);
    });
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: adapter,
    );
    c.read(routerProvider).go('/settings/ai/providers/$pId?setup=$jId');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(polls, 1);
    c.read(routerProvider).go('/frameworks');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(polls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Review screenshots use isolated synthetic API fixtures only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = AiFixtureApi();
    final c = await mountAdmin(
      tester,
      auth: FakeAuth()..login(),
      adapter: Adapter(api.aiRespond),
      captureKey: const ValueKey('a5-capture'),
    );
    final output = Directory('../output/research/ai-provider-form');
    await tester.runAsync(() => output.create(recursive: true));
    for (final theme in [Brightness.light, Brightness.dark]) {
      c.read(adminBrightnessProvider.notifier).set(theme);
      for (final route in {
        'overview': '/settings/ai',
        'providers': '/settings/ai/providers',
        'provider-detail': '/settings/ai/providers/$pId',
        'provider-new': '/settings/ai/providers/new',
        'index': '/settings/ai/indexes/$iId',
      }.entries) {
        c.read(routerProvider).go(route.value);
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('a5-capture')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(bytes!.lengthInBytes, greaterThan(1000));
          await File('${output.path}/${route.key}-${theme.name}.png')
              .writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
        await tester.pumpAndSettle();
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

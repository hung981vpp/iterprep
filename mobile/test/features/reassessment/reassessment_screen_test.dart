import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pull_refresh.dart';

import 'package:go_router/go_router.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/assessment/reassessment_providers.dart';
import 'package:iterprep/features/assessment/presentation/reassessment_routes.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/history/presentation/history_routes.dart';
import 'package:iterprep/features/learning/learning_providers.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/data/learning_journal.dart';
import 'package:iterprep/features/learning/presentation/learning_routes.dart';

import '../../support/fake_onboarding_repository.dart';
import 'reassessment_test_support.dart';

import 'package:iterprep/features/assessment/presentation/assessment_screen.dart';

Future<
  ({ProviderContainer c, GoRouter router, FakeOnboardingRepository career})
>
mountLoop(
  WidgetTester t,
  LoopHarness h, {
  String? route,
  bool dark = false,
  bool realAssessment = false,
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final career = FakeOnboardingRepository()..current = goal;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      apiClientProvider.overrideWithValue(h.h.api),
      preferencesProvider.overrideWithValue(h.h.preferences),
      authRepositoryProvider.overrideWithValue(h.h.auth),
      reassessmentRepositoryProvider.overrideWithValue(h.repository()),
      learningRepositoryProvider.overrideWithValue(
        ApiLearningRepository(
          h.h.api,
          LearningJournal(h.h.preferences, 'learner-1'),
        ),
      ),
    ],
  );
  final router = GoRouter(
    initialLocation:
        route ??
        '/reassessment/${loopScope.planId}/${loopScope.taskId}?goal=${loopScope.goalId}&baseline=${loopScope.baselineId}',
    routes: [
      ...reassessmentRoutes(),
      ...learningRoutes(),
      ...historyRoutes(),
      GoRoute(
        path: '/assessment',
        builder: (_, _) => realAssessment
            ? const AssessmentScreen()
            : const Text('Phiên hiện tại'),
      ),
      GoRoute(
        path: '/competency',
        builder: (_, _) => const Text('Năng lực hiện tại'),
      ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: CupertinoApp.router(
        routerConfig: router,
        theme: appTheme(dark ? Brightness.dark : Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('loop-capture'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (c: c, router: router, career: career);
}

Future<void> tapLoop(WidgetTester t, String text) async {
  if (text == 'Tải lại trạng thái học' && find.text(text).evaluate().isEmpty) {
    await pullRefresh(t);
    return;
  }
  final f = find.text(text);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'active plan REASSESS link binds exact baseline/task without auto start',
    (t) async {
      final h = await loopHarness();
      await mountLoop(t, h, route: '/learning');
      await tapLoop(t, 'Xem bước đánh giá lại');
      expect(find.text('Đánh giá lại'), findsNothing);
      expect(find.byType(CupertinoNavigationBarBackButton), findsOneWidget);
      expect(h.posts, isEmpty);
      await tapLoop(t, 'Bắt đầu đánh giá lại');
      expect(h.starts, 1);
      expect(find.text('Gửi câu trả lời'), findsOneWidget);
      expect(h.posts.single.data, {
        'goal_id': goal.id,
        'mode': 'REASSESS',
        'baseline_id': loopScope.baselineId,
      });
    },
  );
  testWidgets(
    'stable option answer renders comparison; milestone and adjustment require explicit actions',
    (t) async {
      final h = await loopHarness();
      await mountLoop(t, h);
      await tapLoop(t, 'Bắt đầu đánh giá lại');
      await tapLoop(t, 'Phương án thứ hai');
      await tapLoop(t, 'Gửi câu trả lời');
      expect(h.posts.last.data, {
        'item_id': fixtureId(3),
        'option_id': 'option-y',
      });
      expect(find.text('So sánh hai lần đánh giá'), findsOneWidget);
      expect(
        find.textContaining('Chênh lệch ước lượng: 0.85 logit'),
        findsOneWidget,
      );
      expect(h.completions, 0);
      expect(h.adjustments, 0);
      await tapLoop(t, 'Xác nhận nhiệm vụ đánh giá lại');
      expect(h.completions, 0);
      await tapLoop(t, 'Xác nhận');
      expect(h.completions, 1);
      await tapLoop(t, 'Về lộ trình để điều chỉnh');
      expect(h.adjustments, 0);
      await tapLoop(t, 'Yêu cầu điều chỉnh lộ trình');
      expect(h.adjustments, 1);
      expect(find.textContaining('Đang chờ xử lý'), findsOneWidget);
      expect(h.posts.any((r) => r.path.endsWith('/confirm')), false);
      h.jobStatus = 'SUCCEEDED';
      await tapLoop(t, 'Tải lại trạng thái học');
      await tapLoop(t, 'Mở bản nháp đã tạo');
      expect(h.adjustedPlan!['status'], 'DRAFT');
      expect(h.plan['status'], 'ACTIVE');
      expect(h.adjustedPlan!['parent_plan_id'], loopScope.planId);
      await tapLoop(t, 'Xác nhận lộ trình');
      expect(h.plan['status'], 'ACTIVE');
      await tapLoop(t, 'Đồng ý kích hoạt');
      expect(h.adjustedPlan!['status'], 'ACTIVE');
      expect(h.plan['status'], 'SUPERSEDED');

      expect(h.posts.where((r) => r.path.endsWith('/confirm')).length, 1);
    },
  );
  testWidgets(
    'temporal rejection preserves valid historical comparison and does not unlock ADJUST',
    (t) async {
      final h = await loopHarness();
      await h.pin(state: 'COMPLETED');
      h.completeError = 'learning_reassessment_temporal_ineligible';
      await mountLoop(t, h);
      await tapLoop(t, 'Xác nhận nhiệm vụ đánh giá lại');
      await tapLoop(t, 'Xác nhận');
      expect(find.text('So sánh hai lần đánh giá'), findsOneWidget);
      expect(
        find.textContaining('Kết quả lịch sử không tự hoàn thành'),
        findsOneWidget,
      );
      expect(h.completions, 0);
      expect(h.adjustments, 0);
    },
  );
  testWidgets(
    'explicit new REASSESS after rejected early milestone keeps old result',
    (t) async {
      final h = await loopHarness();
      await h.pin(state: 'COMPLETED');
      h.completeError = 'learning_reassessment_temporal_ineligible';
      await mountLoop(t, h);
      await tapLoop(t, 'Xác nhận nhiệm vụ đánh giá lại');
      await tapLoop(t, 'Xác nhận');
      expect(h.starts, 0);
      await tapLoop(t, 'Bắt đầu lần đánh giá lại mới');
      expect(h.starts, 1);
      expect(h.sessions[fixtureId(70)]!['status'], 'COMPLETED');
      expect(find.text('Gửi câu trả lời'), findsOneWidget);
    },
  );
  testWidgets(
    'incompatible scale explicitly withholds comparison and milestone',
    (t) async {
      final h = await loopHarness();
      await h.pin(state: 'COMPLETED');
      h.comparisonError = 'comparison_scope_or_scale_mismatch';
      await mountLoop(t, h);
      expect(find.textContaining('cùng thang đo'), findsOneWidget);
      expect(find.text('So sánh hai lần đánh giá'), findsNothing);
      await tapLoop(t, 'Xác nhận nhiệm vụ đánh giá lại');
      expect(h.posts, isEmpty);
    },
  );
  testWidgets('unpublished evidence hides estimates and comparison', (t) async {
    final h = await loopHarness();
    await h.pin(state: 'COMPLETED');
    h.sessions[fixtureId(70)]!['result_available'] = false;
    await mountLoop(t, h);
    expect(find.textContaining('Chưa đủ điều kiện công bố'), findsOneWidget);
    expect(find.text('So sánh hai lần đánh giá'), findsNothing);
    expect(
      h.h.adapter.requests.any((r) => r.path.endsWith('/comparison')),
      false,
    );
  });
  testWidgets(
    'foreign INITIAL session has explicit exit and no REASSESS substitution',
    (t) async {
      final h = await loopHarness();
      h.add(mode: 'INITIAL');
      await mountLoop(t, h);
      expect(find.textContaining('một phiên khác đang mở'), findsOneWidget);
      await tapLoop(t, 'Bắt đầu đánh giá lại');
      expect(h.posts, isEmpty);
      await tapLoop(t, 'Xem phiên đang mở');
      expect(find.text('Phiên hiện tại'), findsOneWidget);
    },
  );
  testWidgets(
    'prerequisites and stale plan disable start without fake evidence',
    (t) async {
      final h = await loopHarness();
      h.plan['tasks'][0]['status'] = 'PENDING';
      h.plan['usable'] = false;
      await mountLoop(t, h);
      expect(
        find.textContaining('Lộ trình không còn đang sử dụng được'),
        findsOneWidget,
      );
      await tapLoop(t, 'Bắt đầu đánh giá lại');
      expect(h.posts, isEmpty);
    },
  );
  testWidgets('missing baseline fails closed before session POST', (t) async {
    final h = await loopHarness();
    await mountLoop(
      t,
      h,
      route:
          '/reassessment/${loopScope.planId}/${loopScope.taskId}?goal=${goal.id}',
    );
    expect(find.textContaining('bài đánh giá gốc'), findsOneWidget);
    expect(h.posts, isEmpty);
  });
  testWidgets('milestone confirmation invalidated by goal change', (t) async {
    final h = await loopHarness();
    await h.pin(state: 'COMPLETED');
    final m = await mountLoop(t, h);
    await tapLoop(t, 'Xác nhận nhiệm vụ đánh giá lại');
    await m.c
        .read(goalProvider.notifier)
        .save(
          CareerGoal(
            id: fixtureId(99),
            frameworkId: goal.frameworkId,
            version: 1,
            role: 'Other',
            level: 'Fresher',
            technology: 'Python',
            isCurrent: true,
          ),
        );
    await t.pumpAndSettle();
    await tapLoop(t, 'Xác nhận');
    expect(h.posts, isEmpty);
  });
  testWidgets('cancellation confirmation invalidated by logout', (t) async {
    final h = await loopHarness();
    await h.pin();
    await mountLoop(t, h);
    await tapLoop(t, 'Hủy phiên đánh giá lại');
    await h.h.auth.signOut();
    await t.pumpAndSettle();
    await tapLoop(t, 'Xác nhận');
    expect(h.posts, isEmpty);
  });
  testWidgets(
    'history separates INITIAL/REASSESS and reads comparison without mutation',
    (t) async {
      final h = await loopHarness();
      h.add(state: 'COMPLETED', mode: 'INITIAL', id: 1);
      h.add(state: 'COMPLETED');
      await mountLoop(t, h, route: '/history');
      expect(find.text('Đánh giá ban đầu'), findsOneWidget);
      expect(find.text('Đánh giá lại'), findsOneWidget);
      final button = find.byKey(
        ValueKey('assessment-history-${fixtureId(70)}'),
      );
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('So sánh hai lần đánh giá'), findsOneWidget);
      expect(h.posts, isEmpty);
      expect(
        find.textContaining('không tự thay thế hồ sơ năng lực'),
        findsOneWidget,
      );
    },
  );
  testWidgets('history uses server raw cursor and preserves previous rows', (
    t,
  ) async {
    final h = await loopHarness();
    for (var i = 71; i <= 91; i++) {
      h.add(state: 'CANCELLED', id: i, current: false);
    }
    h.entries.sort((a, b) => (b['id'] as String).compareTo(a['id'] as String));
    await mountLoop(t, h, route: '/history');
    await tapLoop(t, 'Tải thêm lịch sử đánh giá');
    final requests = h.h.adapter.requests
        .where((r) => r.path.endsWith('/assessments'))
        .toList();
    expect(requests.last.queryParameters['cursor'], fixtureId(72));
    expect(find.text('Xem kết quả lịch sử'), findsNWidgets(21));
    expect(h.posts, isEmpty);
  });
  testWidgets('history empty and permission errors are explicit', (t) async {
    final h = await loopHarness();
    await mountLoop(t, h, route: '/history');
    expect(find.text('Chưa có phiên đánh giá trong lịch sử.'), findsOneWidget);
    h.onGet = (r) => r.path.endsWith('/assessments')
        ? h.failure('forbidden', status: 403)
        : null;
    await tapLoop(t, 'Tải lại lịch sử');
    expect(find.textContaining('Chưa thể thực hiện đánh giá'), findsOneWidget);
    expect(h.posts, isEmpty);
  });
  testWidgets(
    'uncertain start has explicit same-key retry instead of new assessment',
    (t) async {
      final h = await loopHarness();
      h.onPost = (r) {
        h.post(r);
        throw const ApiFailure('Synthetic lost ACK');
      };
      await mountLoop(t, h);
      await tapLoop(t, 'Bắt đầu đánh giá lại');
      final key = h.posts.single.headers['Idempotency-Key'];
      h.onPost = null;
      await tapLoop(t, 'Thử lại yêu cầu đánh giá');
      expect(h.posts.last.headers['Idempotency-Key'], key);
      expect(h.starts, 1);
    },
  );
  for (final size in [
    const Size(320, 740),
    const Size(844, 390),
    const Size(1024, 768),
  ]) {
    testWidgets('reassessment comparison responsive $size at large text', (
      t,
    ) async {
      final h = await loopHarness();
      await h.pin(state: 'COMPLETED');
      await mountLoop(t, h, size: size, scale: 1.5);
      await tapLoop(t, 'Tải lại đánh giá lại');
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('synthetic reassessment/comparison light and dark screenshots', (
    t,
  ) async {
    await (FontLoader('BeVietnamPro')
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf')))
        .load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
    final dir = Directory('../tmp/9b5-screenshots');
    await t.runAsync(() => dir.create(recursive: true));
    for (final dark in [false, true]) {
      for (final completed in [false, true]) {
        final h = await loopHarness();
        await h.pin(state: completed ? 'COMPLETED' : 'ACTIVE');
        await mountLoop(t, h, dark: dark, size: const Size(430, 3100));
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('loop-capture')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1),
              bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(bytes!.lengthInBytes, greaterThan(1000));
          await File(
            '${dir.path}/${completed ? 'comparison' : 'reassessment'}-${dark ? 'dark' : 'light'}.png',
          ).writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      }
    }
  });
}

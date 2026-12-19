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
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/learning/presentation/learning_routes.dart';
import 'package:iterprep/features/learning/data/learning_journal.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/practice/practice_providers.dart';
import 'package:iterprep/features/practice/domain/practice.dart';
import 'package:iterprep/features/practice/presentation/practice_routes.dart';

import '../../support/fake_onboarding_repository.dart';
import 'practice_test_support.dart';

Future<
  ({ProviderContainer c, GoRouter router, FakeOnboardingRepository career})
>
mount(
  WidgetTester t,
  PracticeHarness h, {
  String? route,
  bool dark = false,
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
      practiceRepositoryProvider.overrideWithValue(h.repository()),
      practiceClockProvider.overrideWithValue(() => now),
      apiClientProvider.overrideWithValue(h.api),
      preferencesProvider.overrideWithValue(h.preferences),
      authRepositoryProvider.overrideWithValue(h.auth),
    ],
  );
  final router = GoRouter(
    initialLocation:
        route ??
        '/practice/${scope.planId}/${scope.taskId}?goal=${scope.goalId}',
    routes: [
      ...practiceRoutes(),
      ...learningRoutes(),
      GoRoute(path: '/home', builder: (_, _) => const Text('Trang chủ')),
      GoRoute(
        path: '/competency',
        builder: (_, _) => const Text('Hồ sơ năng lực'),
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
            key: const ValueKey('practice-capture'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (c: c, router: router, career: career);
}

Future<void> tap(WidgetTester t, String label) async {
  if (label == 'Tải lại nhiệm vụ' && find.text(label).evaluate().isEmpty) {
    await pullRefresh(t);
    return;
  }
  final finder = find.text(label);
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'server-completed task still focuses its permitted answered feedback',
    (t) async {
      final h = await harness();
      await h.seed(state: 'ANSWERED');
      h.plan['tasks'][1]['status'] = 'COMPLETED';
      await mount(t, h);
      expect(
        find.text('Đã ghi nhận: trả lời đúng').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Đáp án: Giá trị 6'), findsOneWidget);
      expect(find.text('Nhận câu luyện tập'), findsNothing);
      expect(find.text('Yêu cầu sinh câu AI'), findsNothing);
      expect(h.posts, isEmpty);
    },
  );

  testWidgets(
    'new issued item and feedback take focus without a second request',
    (t) async {
      final h = await harness();
      await mount(t, h);
      await tap(t, 'Nhận câu luyện tập');
      expect(find.text('SELECT 3 * 2;').hitTestable(), findsOneWidget);
      expect(h.issueCount, 1);
      await tap(t, 'Giá trị 3');
      await tap(t, 'Gửi đáp án luyện tập');
      expect(
        find.text('Đã ghi nhận: trả lời chưa đúng').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Đáp án: Giá trị 6'), findsOneWidget);
      expect(h.answerCount, 1);
      expect(h.issueCount, 1);
    },
  );

  testWidgets(
    'active plan links to exact task/goal and does not issue automatically',
    (t) async {
      final h = await harness(), m = await mount(t, h, route: '/learning');
      await t.ensureVisible(find.text('Mở nhiệm vụ học').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Mở nhiệm vụ học').last);
      await t.pumpAndSettle();
      expect(
        m.router.state.uri.path,
        '/practice/${scope.planId}/${scope.taskId}',
      );
      expect(m.router.state.uri.queryParameters['goal'], scope.goalId);
      expect(h.posts, isEmpty);
    },
  );
  testWidgets(
    'explicit issuance shows options but never premature correctness or explanation',
    (t) async {
      final h = await harness();
      await mount(t, h);
      expect(h.posts, isEmpty);
      await tap(t, 'Nhận câu luyện tập');
      expect(find.text('SELECT 3 * 2;'), findsOneWidget);
      expect(find.text('Giá trị 6'), findsOneWidget);
      expect(find.textContaining('Đáp án:'), findsNothing);
      expect(
        find.text(h.f['answered']['feedback']['explanation'] as String),
        findsNothing,
      );
      expect(h.issueCount, 1);
    },
  );
  testWidgets(
    'stable option selection submits once and renders server feedback',
    (t) async {
      final h = await harness();
      await h.seed();
      await mount(t, h);
      await tap(t, 'Giá trị 3');
      await tap(t, 'Gửi đáp án luyện tập');
      expect(h.posts.single.data, {'option_id': 'stable-three'});
      expect(find.text('Đã ghi nhận: trả lời chưa đúng'), findsOneWidget);
      expect(find.text('Đáp án: Giá trị 6'), findsOneWidget);
      expect(
        find.text(h.f['answered']['feedback']['explanation'] as String),
        findsOneWidget,
      );
      expect(
        find.textContaining('không phải kết luận đạt năng lực'),
        findsOneWidget,
      );
      expect(h.answerCount, 1);
    },
  );
  testWidgets(
    'hint renders permitted excerpt with source without another item',
    (t) async {
      final h = await harness();
      await h.seed();
      await mount(t, h);
      await tap(t, 'Xem gợi ý từ nguồn');
      expect(find.text(h.f['hint']['hint']['text'] as String), findsOneWidget);
      expect(find.textContaining('Trích nguồn:'), findsOneWidget);
      expect(h.hintCount, 1);
      expect(h.posts.length, 1);
    },
  );
  testWidgets(
    'report uses explicit bounded category and server acknowledgement',
    (t) async {
      final h = await harness();
      await h.seed();
      await mount(t, h);
      await tap(t, 'Báo cáo câu hỏi');
      expect(h.reportCount, 0);
      await t.tap(find.text('Đáp án hoặc lời giải có vấn đề'));
      await t.pumpAndSettle();
      expect(h.posts.single.data, {'reason': 'Đáp án hoặc lời giải có vấn đề'});
      expect(h.reportCount, 1);
      expect(
        find.text('Server đã tiếp nhận báo cáo cho câu này.'),
        findsOneWidget,
      );
    },
  );
  testWidgets('account change invalidates reporting sheet', (t) async {
    final h = await harness();
    await h.seed();
    await mount(t, h);
    await tap(t, 'Báo cáo câu hỏi');
    h.auth.emit(const AuthSnapshot());
    await t.pumpAndSettle();
    await t.tap(find.text('Đáp án hoặc lời giải có vấn đề'));
    await t.pumpAndSettle();
    expect(h.reportCount, 0);
  });
  testWidgets(
    'STUDY completion requires explicit acknowledgement and backend PlanView',
    (t) async {
      final h = await harness();
      h.plan['tasks'][0]['status'] = 'PENDING';
      await mount(
        t,
        h,
        route:
            '/practice/${studyScope.planId}/${studyScope.taskId}?goal=${studyScope.goalId}',
      );
      await tap(t, 'Đánh dấu đã đọc tài liệu');
      expect(h.posts, isEmpty);
      await t.tap(find.text('Gửi kiểm tra'));
      await t.pumpAndSettle();
      expect(h.completeCount, 1);
      expect(find.text('Đã hoàn thành'), findsOneWidget);
      expect(h.posts.single.path, 'tasks/${studyScope.taskId}/complete');
    },
  );
  testWidgets('completion remains rejected when backend criteria are unmet', (
    t,
  ) async {
    final h = await harness();
    await mount(t, h);
    await tap(t, 'Yêu cầu kiểm tra hoàn thành');
    await t.tap(find.text('Gửi kiểm tra'));
    await t.pumpAndSettle();
    expect(find.textContaining('Chưa đáp ứng tiêu chí'), findsOneWidget);
    expect(h.completeCount, 0);
    expect(find.text('Đã hoàn thành'), findsNothing);
  });
  testWidgets('completion dialog cannot cross a current goal change', (
    t,
  ) async {
    final h = await harness(), m = await mount(t, h);
    await tap(t, 'Yêu cầu kiểm tra hoàn thành');
    await m.c
        .read(goalProvider.notifier)
        .save(
          CareerGoal(
            id: fixtureId(98),
            frameworkId: goal.frameworkId,
            version: 1,
            role: 'Mobile Developer',
            level: 'Fresher',
            technology: 'Flutter',
            isCurrent: true,
          ),
        );
    await t.pumpAndSettle();
    await t.tap(find.text('Gửi kiểm tra'));
    await t.pumpAndSettle();
    expect(h.posts, isEmpty);
  });
  testWidgets(
    'prerequisites and unusable plans block mutation without inventing progress',
    (t) async {
      final h = await harness();
      h.plan['tasks'][0]['status'] = 'PENDING';
      h.plan['usable'] = false;
      await mount(t, h);
      expect(
        find.textContaining('Hãy hoàn thành các nhiệm vụ trước'),
        findsOneWidget,
      );
      expect(find.textContaining('Chỉ xem lịch sử'), findsOneWidget);
      await tap(t, 'Nhận câu luyện tập');
      await tap(t, 'Yêu cầu sinh câu AI');
      expect(h.posts, isEmpty);
    },
  );
  testWidgets(
    'difficulty options are explicit and generated DRAFT is never practice content',
    (t) async {
      final h = await harness();
      h.f['readiness'] = {
        'ready': false,
        'code': 'practice_bank_unavailable_or_pending_review',
      };
      await mount(t, h);
      await tap(t, 'Thử thách');
      await tap(t, 'Yêu cầu sinh câu AI');
      expect(h.posts.single.data, {'difficulty': 'CHALLENGING'});
      expect(find.text('Đang chờ sinh câu'), findsOneWidget);
      expect(find.text('Giá trị 6'), findsNothing);
      expect(h.issueCount, 0);
    },
  );
  testWidgets(
    'completed generation still waiting review never issues a question',
    (t) async {
      final h = await harness();
      final repo = h.repository();
      await repo.remember(
        scope,
        const PracticeCheckpoint(),
        PracticeCheckpoint(jobId: fixtureId(61)),
      );
      await mount(t, h);
      expect(find.textContaining('kiểm duyệt và phát hành'), findsOneWidget);
      expect(find.text('Giá trị 6'), findsNothing);
      expect(h.posts, isEmpty);
    },
  );
  testWidgets(
    'expired or withdrawn issued item is read-only and never replaced on load',
    (t) async {
      final h = await harness();
      await h.seed();
      h.items[fixtureId(60)]!['expires_at'] = '2000-01-01T00:00:00Z';
      h.items[fixtureId(60)]!['evidence_current'] = false;
      await mount(t, h);
      expect(
        find.textContaining('Thời hạn trên thiết bị đã qua'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Nguồn hoặc nội dung không còn'),
        findsOneWidget,
      );
      await tap(t, 'Giá trị 6');
      await tap(t, 'Gửi đáp án luyện tập');
      await tap(t, 'Xem gợi ý từ nguồn');
      expect(h.posts, isEmpty);
    },
  );
  testWidgets(
    'historical answered feedback is labeled when evidence was withdrawn',
    (t) async {
      final h = await harness();
      await h.seed(state: 'ANSWERED');
      h.items[fixtureId(60)]!['evidence_current'] = false;
      await mount(t, h);
      expect(find.textContaining('chỉ là lịch sử'), findsOneWidget);
      expect(find.text('Đã ghi nhận: trả lời đúng'), findsOneWidget);
      expect(h.posts, isEmpty);
    },
  );
  testWidgets('history GET restores issued item without new exposure request', (
    t,
  ) async {
    final h = await harness();
    await h.seed();
    final repo = h.repository(), cp = await h.repository().checkpoint(scope);
    await repo.remember(scope, cp, const PracticeCheckpoint());
    await mount(t, h);
    await tap(t, 'Xem lượt luyện tập');
    expect(find.text('Giá trị 6'), findsOneWidget);
    expect(h.posts, isEmpty);
  });
  testWidgets(
    'provider unavailable is sanitized and uncertain retries stay on the same request',
    (t) async {
      final h = await harness();
      h.onPost = (_) => jsonResponse({
        'detail': {
          'code': 'ai_provider_unavailable',
          'message': 'SECRET CANARY',
        },
      }, status: 503);
      await mount(t, h);
      await tap(t, 'Yêu cầu sinh câu AI');
      expect(find.textContaining('AI chưa sẵn sàng'), findsOneWidget);
      expect(find.textContaining('CANARY'), findsNothing);
      final key = h.posts.single.headers['Idempotency-Key'];
      await tap(t, 'Thử lại yêu cầu đang chờ');
      expect(h.posts.last.headers['Idempotency-Key'], key);
      expect(h.issueCount, 0);
    },
  );
  testWidgets('REASSESS navigation keeps exact task without starting INITIAL', (
    t,
  ) async {
    final h = await harness();
    h.plan['tasks'][1]['task_type'] = 'REASSESS';
    await mount(t, h);
    expect(find.text('Mở đánh giá lại'), findsOneWidget);
    expect(find.text('Nhận câu luyện tập'), findsNothing);
    expect(find.text('Yêu cầu kiểm tra hoàn thành'), findsNothing);
    expect(h.posts, isEmpty);
  });
  testWidgets('error and permission states withhold question feedback', (
    t,
  ) async {
    final h = await harness();
    h.onGet = (_) => jsonResponse({
      'detail': {'code': 'forbidden', 'message': 'SECRET'},
    }, status: 403);
    await mount(t, h);
    expect(find.textContaining('quyền truy cập'), findsOneWidget);
    expect(find.textContaining('SECRET'), findsNothing);
    expect(find.text('Giá trị 6'), findsNothing);
  });

  testWidgets(
    'historical plan task remains navigable as read-only practice history',
    (t) async {
      final h = await harness();
      h.plan['status'] = 'SUPERSEDED';
      h.plan['usable'] = false;
      h.onGet = (r) {
        if (r.path.endsWith('active-plan')) return jsonResponse(null);
        return null;
      };
      final journal = LearningJournal(h.preferences, 'learner-1');
      await journal.compareAndSet(
        scope.goalId,
        const LearningCheckpoint(),
        LearningCheckpoint(planId: scope.planId),
      );
      final m = await mount(t, h, route: '/learning');
      final action = find.text('Xem lịch sử nhiệm vụ').last;
      await t.ensureVisible(action);
      await t.pumpAndSettle();
      await t.tap(action);
      await t.pumpAndSettle();
      expect(
        m.router.state.uri.path,
        '/practice/${scope.planId}/${scope.taskId}',
      );
      expect(find.textContaining('Chỉ xem lịch sử'), findsOneWidget);
      expect(h.posts, isEmpty);
    },
  );
  testWidgets(
    'task history pagination uses last raw goal cursor even when page has other tasks',
    (t) async {
      final h = await harness();
      h.onGet = (r) {
        if (!r.path.endsWith('practice-history')) {
          return null;
        }
        if (r.queryParameters['cursor'] == null) {
          return jsonResponse([
            for (var i = 0; i < 20; i++)
              {
                ...practiceFixture()['history'][0],
                'id': fixtureId(200 - i),
                'task_id': studyScope.taskId,
              },
          ]);
        }
        expect(r.queryParameters['cursor'], fixtureId(181));
        return jsonResponse(practiceFixture()['history']);
      };
      await mount(t, h);
      expect(
        find.byKey(ValueKey('practice-history-${fixtureId(60)}')),
        findsNothing,
      );
      await tap(t, 'Tải thêm lịch sử');
      expect(
        find.byKey(ValueKey('practice-history-${fixtureId(60)}')),
        findsOneWidget,
      );
      expect(h.posts, isEmpty);
    },
  );
  for (final size in [
    const Size(320, 740),
    const Size(844, 390),
    const Size(1024, 768),
  ]) {
    testWidgets('practice layout $size supports large text without overflow', (
      t,
    ) async {
      final h = await harness();
      await h.seed();
      await mount(t, h, size: size, scale: 1.5);
      await tap(t, 'Tải lại nhiệm vụ');
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('synthetic question/feedback light and dark screenshots', (
    t,
  ) async {
    await (FontLoader('BeVietnamPro')
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf')))
        .load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
    final output = Directory('../tmp/9b4-screenshots');
    await t.runAsync(() => output.create(recursive: true));
    for (final dark in [false, true]) {
      for (final answered in [false, true]) {
        final h = await harness();
        await h.seed(state: answered ? 'ANSWERED' : 'ISSUED');
        await mount(t, h, dark: dark, size: const Size(430, 3100));
        final b = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('practice-capture')),
        );
        await t.runAsync(() async {
          final image = await b.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(bytes!.lengthInBytes, greaterThan(1000));
          await File(
            '${output.path}/${answered ? "feedback" : "question"}-${dark ? "dark" : "light"}.png',
          ).writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      }
    }
  });
}

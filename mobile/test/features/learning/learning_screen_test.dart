import 'dart:async';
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
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/learning_providers.dart';
import 'package:iterprep/features/learning/presentation/learning_routes.dart';
import 'package:iterprep/features/assistant/presentation/assistant_routes.dart';

import '../../support/fake_auth_repository.dart';
import '../../support/fake_onboarding_repository.dart';
import 'learning_test_support.dart';

Future<
  ({
    ProviderContainer c,
    GoRouter router,
    FakeAuthRepository auth,
    FakeOnboardingRepository career,
  })
>
mount(
  WidgetTester t,
  LearningFake repo, {
  String route = '/learning',
  bool dark = false,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool noGoal = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final auth = FakeAuthRepository()..signedIn();
  addTearDown(auth.dispose);
  final career = FakeOnboardingRepository()..current = noGoal ? null : goal;
  final c = ProviderContainer(
    overrides: [
      learningRepositoryProvider.overrideWithValue(repo),
      careerRepositoryProvider.overrideWithValue(career),
      authRepositoryProvider.overrideWithValue(auth),
    ],
  );
  addTearDown(c.dispose);
  final router = GoRouter(
    initialLocation: route,
    routes: [
      ...learningRoutes(),
      ...assistantRoutes(),
      GoRoute(path: '/goal', builder: (_, _) => const Text('Chọn vị trí')),
      GoRoute(
        path: '/assessment',
        builder: (_, _) => const Text('Bài đánh giá'),
      ),
      GoRoute(
        path: '/competency',
        builder: (_, _) => const Text('Hồ sơ năng lực'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: CupertinoApp.router(
        routerConfig: router,
        theme: appTheme(dark ? Brightness.dark : Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: RepaintBoundary(
            key: const ValueKey('learning-capture'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  return (c: c, router: router, auth: auth, career: career);
}

Future<void> tap(WidgetTester t, String label) async {
  if (label == 'Tải lại trạng thái học' &&
      find.text(label).evaluate().isEmpty) {
    await pullRefresh(t);
    return;
  }
  final f = find.text(label);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> expandTask(WidgetTester t, String id) async {
  final title = find.descendant(
    of: find.byKey(ValueKey('task-details-$id')),
    matching: find.textContaining('Lý do & nguồn'),
  );
  await t.ensureVisible(title);
  await t.pumpAndSettle();
  await t.tap(title);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('skipped tasks are not counted as completed learning', (t) async {
    final raw = Map<String, dynamic>.from(learningFixture()['active'] as Map);
    (raw['tasks'] as List).first['status'] = 'SKIPPED';
    final repo = LearningFake()..active = ApiLearningRepository.parsePlan(raw);
    await mount(t, repo);
    await t.pumpAndSettle();
    expect(find.text('Đã hoàn thành 0/2 nhiệm vụ'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(repo.commands, isEmpty);
  });

  for (final state in ['draft', 'unusable']) {
    testWidgets('$state plan does not advertise active task progress', (
      t,
    ) async {
      final repo = LearningFake();
      if (state == 'draft') {
        repo.selected = planFixture();
      } else {
        repo.active = planFixture(state: 'ACTIVE', usable: false);
      }
      await mount(t, repo);
      await t.pumpAndSettle();
      expect(
        find.textContaining(RegExp(r'Đã hoàn thành \d+/\d+ nhiệm vụ')),
        findsNothing,
      );
      expect(repo.commands, isEmpty);
    });
  }

  testWidgets('missing assessment offers a route without generating a plan', (
    t,
  ) async {
    final repo = LearningFake()
      ..ready = const LearningReadiness(false, 'assessment_required');
    await mount(t, repo);
    await t.pumpAndSettle();
    expect(find.text('Chuẩn bị lộ trình ôn tập'), findsOneWidget);
    expect(
      t
          .widget<CupertinoButton>(
            find.widgetWithText(CupertinoButton, 'Yêu cầu tạo lộ trình AI'),
          )
          .onPressed,
      isNull,
    );
    await tap(t, 'Tới màn Đánh giá');
    expect(find.text('Bài đánh giá'), findsOneWidget);
    expect(repo.commands, isEmpty);
  });

  testWidgets(
    'provider problem does not send learner back for another assessment',
    (t) async {
      final repo = LearningFake()
        ..ready = const LearningReadiness(false, 'ai_provider_unavailable');
      await mount(t, repo);
      await t.pumpAndSettle();
      expect(find.text('Tới màn Đánh giá'), findsNothing);
      expect(find.textContaining('Dịch vụ AI chưa sẵn sàng'), findsOneWidget);
      expect(repo.commands, isEmpty);
    },
  );

  testWidgets('provenance disclosure preserves exact IDs without mutations', (
    t,
  ) async {
    final r = LearningFake()..selected = planFixture();
    await mount(t, r);
    await t.pumpAndSettle();
    final task = r.selected!.tasks.first,
        source = r.selected!.tasks.first.sources.first;
    expect(find.text('Phiên bản nguồn: ${source.versionId}'), findsNothing);
    expect(find.text('Tiêu chí hoàn thành: ${task.criteria}'), findsOneWidget);
    await expandTask(t, task.id);
    expect(find.text('Phiên bản nguồn: ${source.versionId}'), findsOneWidget);
    expect(find.text('Trích đoạn: ${source.chunkId}'), findsOneWidget);
    expect(find.text(source.locator), findsOneWidget);
    expect(r.commands, isEmpty);
    expect(r.writes, isEmpty);
  });
  testWidgets(
    'assistant stays separate from active learning without invoking AI',
    (t) async {
      final r = LearningFake()..active = planFixture(state: 'ACTIVE');
      final m = await mount(t, r, route: '/ai');
      await t.pumpAndSettle();
      expect(find.text('Hiểu phạm vi biến Python'), findsNothing);
      expect(find.text('Lộ trình của tôi'), findsNothing);
      m.router.go('/learning');
      await t.pumpAndSettle();
      expect(find.text('Hiểu phạm vi biến Python'), findsOneWidget);
      expect(r.commands, isEmpty);
    },
  );

  testWidgets(
    'generation is explicit; opening or refreshing performs no mutation',
    (t) async {
      final r = LearningFake();
      await mount(t, r);
      await t.pumpAndSettle();
      expect(r.commands, isEmpty);
      await tap(t, 'Tải lại trạng thái học');
      expect(r.commands, isEmpty);
      await tap(t, 'Yêu cầu tạo lộ trình AI');
      expect(r.commands.single.command, LearningCommand.generate);
      expect(find.text('Đang chờ xử lý'), findsOneWidget);
    },
  );
  testWidgets(
    'unavailable provider never enables generation or fabricates a draft',
    (t) async {
      final r = LearningFake()..unavailable();
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.textContaining('Dịch vụ AI chưa sẵn sàng'), findsOneWidget);
      await tap(t, 'Yêu cầu tạo lộ trình AI');
      expect(r.commands, isEmpty);
      expect(find.text('Xác nhận lộ trình'), findsNothing);
    },
  );
  testWidgets('no goal offers selection without loading personalized plan', (
    t,
  ) async {
    final r = LearningFake();
    await mount(t, r, noGoal: true);
    await t.pumpAndSettle();
    expect(r.loads, 0);
    await tap(t, 'Chọn mục tiêu');
    expect(find.text('Chọn vị trí'), findsOneWidget);
  });
  for (final status in ['QUEUED', 'RUNNING', 'FAILED', 'FALLBACK']) {
    testWidgets(
      'owned job lifecycle $status is restored without automatic retry',
      (t) async {
        final r = LearningFake()
          ..job = LearningJob(
            fixtureId(11),
            status,
            'PLAN',
            errorCode: status == 'FAILED'
                ? 'managed_provider_unavailable'
                : null,
          );
        await mount(t, r);
        await t.pumpAndSettle();
        expect(find.text('Mã yêu cầu: ${fixtureId(11)}'), findsNothing);
        await tap(t, 'Chi tiết yêu cầu');
        expect(find.text('Mã yêu cầu: ${fixtureId(11)}'), findsOneWidget);
        expect(r.commands, isEmpty);
        if (status == 'FALLBACK') {
          expect(
            find.textContaining('không phải lộ trình cá nhân hóa'),
            findsOneWidget,
          );
        }
        expect(find.text('Xác nhận lộ trình'), findsNothing);
      },
    );
  }
  testWidgets(
    'successful job requires explicit materialize and learner confirmation',
    (t) async {
      final r = LearningFake()
        ..job = LearningJob(
          fixtureId(11),
          'SUCCEEDED',
          'PLAN',
          resultType: 'PLAN_DRAFT',
        );
      r.checkpoints[goal.id!] = LearningCheckpoint(
        jobId: fixtureId(11),
        assessmentId: fixtureId(1),
      );
      await mount(t, r);
      await t.pumpAndSettle();
      expect(r.commands, isEmpty);
      await tap(t, 'Mở bản nháp đã tạo');
      expect(r.commands.single.command, LearningCommand.materialize);
      expect(r.active, isNull);
      expect(find.text('Hiểu phạm vi biến Python'), findsOneWidget);
      expect(find.textContaining('Tiêu chí hoàn thành:'), findsNWidgets(2));
      for (final task in r.selected!.tasks) {
        await expandTask(t, task.id);
      }
      expect(
        find.text('Tài liệu tổng hợp được phép dùng · mục 2.1'),
        findsNWidgets(2),
      );
      await tap(t, 'Xác nhận lộ trình');
      expect(r.commands.length, 1);
      await t.tap(find.text('Đồng ý kích hoạt'));
      await t.pumpAndSettle();
      expect(r.commands.last.command, LearningCommand.confirm);
      expect(r.active?.status, 'ACTIVE');
      expect(find.text('Đang học'), findsOneWidget);
      expect(find.text('Đã hoàn thành 1/2 nhiệm vụ'), findsOneWidget);
    },
  );
  testWidgets('reject requires confirmation and preserves historical draft', (
    t,
  ) async {
    final r = LearningFake()..selected = planFixture();
    await mount(t, r);
    await t.pumpAndSettle();
    await tap(t, 'Từ chối bản nháp');
    expect(r.commands, isEmpty);
    await t.tap(find.text('Đồng ý từ chối'));
    await t.pumpAndSettle();
    expect(r.commands.single.command, LearningCommand.reject);
    expect(r.selected!.status, 'REJECTED');
    expect(r.active, isNull);
  });
  testWidgets('dialog cancellation never activates a plan', (t) async {
    final r = LearningFake()..selected = planFixture();
    await mount(t, r);
    await t.pumpAndSettle();
    await tap(t, 'Xác nhận lộ trình');
    await t.tap(find.text('Quay lại'));
    await t.pumpAndSettle();
    expect(r.commands, isEmpty);
  });
  testWidgets('session change invalidates an open confirmation', (t) async {
    final r = LearningFake()..selected = planFixture();
    final m = await mount(t, r);
    await t.pumpAndSettle();
    await tap(t, 'Xác nhận lộ trình');
    m.auth.emit(const AuthSnapshot());
    await t.pumpAndSettle();
    await t.tap(find.text('Đồng ý kích hoạt'));
    await t.pumpAndSettle();
    expect(r.commands, isEmpty);
  });
  testWidgets('goal change invalidates an open confirmation', (t) async {
    final r = LearningFake()..selected = planFixture();
    final m = await mount(t, r);
    await t.pumpAndSettle();
    await tap(t, 'Xác nhận lộ trình');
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
    await t.tap(find.text('Đồng ý kích hoạt'));
    await t.pumpAndSettle();
    expect(r.commands, isEmpty);
  });
  testWidgets(
    'active plan shows server progress and skill names, not invented percentages',
    (t) async {
      final r = LearningFake()..active = planFixture(state: 'ACTIVE');
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.text('Đang học'), findsOneWidget);
      expect(find.text('Đã hoàn thành 1/2 nhiệm vụ'), findsOneWidget);
      expect(find.text('SQL quan hệ · Luyện tập'), findsOneWidget);
      expect(
        find.text(
          'Đã ghi nhận: 4 lượt luyện tập · 2 lượt đủ tiêu chí · 3 lượt đúng',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('%'), findsNothing);
      expect(find.text('Xác nhận lộ trình'), findsNothing);
      expect(r.commands, isEmpty);
    },
  );
  testWidgets(
    'stale active plan exposes server recovery without automatic replacement',
    (t) async {
      final r = LearningFake()
        ..active = planFixture(state: 'ACTIVE', usable: false);
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.textContaining('không tự chuyển tiến độ cũ'), findsOneWidget);
      expect(r.commands, isEmpty);
      await tap(t, 'Yêu cầu bản nháp thay thế');
      expect(r.commands.single.command, LearningCommand.replace);
      expect(r.active!.status, 'ACTIVE');
    },
  );
  testWidgets('recovery requiring new evidence remains unavailable', (t) async {
    final r = LearningFake()
      ..active = planFixture(state: 'ACTIVE', usable: false)
      ..recovery = const LearningReadiness(false, 'new_assessment_required');
    await mount(t, r);
    await t.pumpAndSettle();
    expect(find.textContaining('Cần kết quả đánh giá'), findsOneWidget);
    await tap(t, 'Yêu cầu bản nháp thay thế');
    expect(r.commands, isEmpty);
  });
  testWidgets(
    'unknown failures are sanitized and pending replay survives navigation',
    (t) async {
      final r = LearningFake()..networkFailure();
      final m = await mount(t, r);
      await t.pumpAndSettle();
      await tap(t, 'Yêu cầu tạo lộ trình AI');
      expect(find.textContaining('PRIVATE'), findsNothing);
      expect(find.text('Thử lại yêu cầu đang chờ'), findsOneWidget);
      final key = r.commands.single.key;
      m.router.go('/ai');
      await t.pumpAndSettle();
      expect(r.commands.length, 1);
      m.router.go('/learning');
      await t.pumpAndSettle();
      await tap(t, 'Thử lại yêu cầu đang chờ');
      expect(r.commands.last.key, key);
    },
  );
  testWidgets('three uncertain attempts cannot be reset through UI reload', (
    t,
  ) async {
    final r = LearningFake()..pending(attempts: 3);
    await mount(t, r);
    await t.pumpAndSettle();
    expect(find.text('Đã đạt giới hạn 3 lần gửi'), findsOneWidget);
    await tap(t, 'Đã đạt giới hạn 3 lần gửi');
    expect(r.commands, isEmpty);
  });
  testWidgets(
    'loading and failed state never display old personalized content',
    (t) async {
      final r = LearningFake()..loadWait = Completer<LearningBundle>();
      await mount(t, r);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      r.loadWait!.completeError(
        const ApiFailure('PRIVATE', code: 'forbidden', statusCode: 403),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('quyền truy cập'), findsOneWidget);
      expect(find.text('PRIVATE'), findsNothing);
      expect(find.text('Xác nhận lộ trình'), findsNothing);
    },
  );
  testWidgets('current goal refresh error hides cached plan', (t) async {
    final r = LearningFake()..selected = planFixture();
    final m = await mount(t, r);
    await t.pumpAndSettle();
    m.career.failRead = true;
    m.c.invalidate(goalRefreshProvider);
    await t.pumpAndSettle();
    expect(find.textContaining('Chưa xác minh được mục tiêu'), findsOneWidget);
    expect(find.text('Xác nhận lộ trình'), findsNothing);
  });
  for (final route in [
    '/learning?goal=old-goal',
    '/learning?assessment=old-assessment',
  ]) {
    testWidgets('stale navigation $route cannot generate with new evidence', (
      t,
    ) async {
      final r = LearningFake();
      await mount(t, r, route: route);
      await t.pumpAndSettle();
      expect(find.text('Yêu cầu tạo lộ trình AI'), findsNothing);
      expect(find.text('Xem không gian học hiện tại'), findsOneWidget);
      expect(r.commands, isEmpty);
    });
  }
  testWidgets('AI screen presents chat without issuing learning commands', (
    t,
  ) async {
    final r = LearningFake();
    await mount(t, r, route: '/ai');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('assistant-composer')), findsOneWidget);
    expect(find.text('Trò chuyện đang được chuẩn bị'), findsNothing);
    expect(find.text('Lộ trình của tôi'), findsNothing);
    expect(r.commands, isEmpty);
  });

  testWidgets(
    'unusable draft rejection exits stale content without activation',
    (t) async {
      final r = LearningFake()..selected = planFixture(usable: false);
      await mount(t, r);
      await t.pumpAndSettle();
      await tap(t, 'Xác nhận lộ trình');
      expect(find.text('Đồng ý kích hoạt'), findsNothing);
      expect(r.commands, isEmpty);
      await tap(t, 'Từ chối bản nháp');
      await t.tap(find.text('Đồng ý từ chối'));
      await t.pumpAndSettle();
      expect(r.commands.single.command, LearningCommand.reject);
      expect(find.text('Yêu cầu tạo lộ trình AI'), findsOneWidget);
    },
  );
  testWidgets(
    'server history restores an existing draft without local output cache',
    (t) async {
      final r = LearningFake()..selected = planFixture();
      r.histories.add(LearningHistory(fixtureId(10), 1, 'DRAFT', fixtureId(1)));
      await mount(t, r);
      await t.pumpAndSettle();
      await tap(t, 'Các phiên bản lộ trình');
      await tap(t, 'Xem phiên bản 1');
      expect(r.checkpoints[goal.id]!.planId, fixtureId(10));
      expect(r.commands, isEmpty);
      expect(find.text('Xác nhận lộ trình'), findsOneWidget);
    },
  );
  for (final size in [
    const Size(320, 740),
    const Size(844, 390),
    const Size(1024, 768),
  ]) {
    testWidgets('responsive plan at $size with large text', (t) async {
      final r = LearningFake()..selected = planFixture();
      await mount(t, r, size: size, textScale: 1.5);
      await t.pumpAndSettle();
      await tap(t, 'Tải lại trạng thái học');
      expect(t.takeException(), isNull);
    });
    for (final dark in [false, true]) {
      testWidgets('learning preparation at $size 2x dark=$dark', (t) async {
        final repo = LearningFake()
          ..ready = const LearningReadiness(false, 'assessment_required');
        await mount(t, repo, size: size, textScale: 2, dark: dark);
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Tới màn Đánh giá'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(repo.commands, isEmpty);
      });
    }
  }
  testWidgets('synthetic learning review screenshots light and dark', (
    t,
  ) async {
    await (FontLoader(
      'GoogleSans',
    )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
    final output = Directory('../output/research/learning-flow');
    await t.runAsync(() => output.create(recursive: true));
    for (final dark in [false, true]) {
      for (final state in ['intro', 'blocked', 'draft', 'active']) {
        final r = LearningFake();
        if (state == 'active') {
          r.active = planFixture(state: 'ACTIVE');
        } else if (state == 'draft') {
          r.selected = planFixture();
        } else if (state == 'blocked') {
          r.ready = const LearningReadiness(false, 'assessment_required');
        }
        await mount(
          t,
          r,
          dark: dark,
          size: state == 'draft' || state == 'active'
              ? const Size(430, 2600)
              : const Size(390, 1000),
        );
        await t.pumpAndSettle();
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('learning-capture')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(bytes!.lengthInBytes, greaterThan(1000));
          await File(
            '${output.path}/synthetic-$state-${dark ? "dark" : "light"}.png',
          ).writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      }
    }
  });
}

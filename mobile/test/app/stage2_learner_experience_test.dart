import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/assessment/assessment.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/presentation/assessment_screen.dart';
import 'package:iterprep/features/assessment/presentation/reassessment_screen.dart';
import 'package:iterprep/features/assessment/reassessment_providers.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/competency/competency_providers.dart';
import 'package:iterprep/features/competency/domain/competency_profile.dart';
import 'package:iterprep/features/competency/presentation/competency_screen.dart';
import 'package:iterprep/features/history/presentation/history_screen.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/data/learning_journal.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/learning/learning_providers.dart';
import 'package:iterprep/features/learning/presentation/learning_screen.dart';
import 'package:iterprep/features/practice/practice_providers.dart';
import 'package:iterprep/features/practice/presentation/practice_screen.dart';
import 'package:iterprep/shared/widgets/widgets.dart';

import '../features/assessment/assessment_test.dart' as a;
import '../features/competency/competency_screen_test.dart' as c;
import '../features/learning/learning_test_support.dart' as l;
import '../features/practice/practice_test_support.dart' as p;
import '../features/reassessment/reassessment_test_support.dart' as r;
import '../support/fake_auth_repository.dart';
import '../support/fake_onboarding_repository.dart';

/// Learner-flow checks for the Stage 2 screens. Every response comes from the
/// isolated fixtures the feature tests already use: no backend, credential or
/// account is involved, and nothing here can reach a live provider.

const captureKey = ValueKey('stage2-capture');

class Env {
  const Env({
    this.dark = false,
    this.size = const Size(390, 844),
    this.scale = 1.0,
    this.reduceMotion = false,
  });
  final bool dark, reduceMotion;
  final Size size;
  final double scale;
}

class Built {
  Built(this.screen, this.overrides, [this.after]);
  final Widget screen;
  final List<Override> overrides;
  final Future<void> Function(WidgetTester)? after;
}

class Scenario {
  const Scenario(this.name, this.tall, this.build, {this.marker});
  final String name;
  final double tall;
  final Future<Built> Function() build;
  final Finder Function()? marker;
}

Future<void> loadFonts() async {
  await (FontLoader('BeVietnamPro')
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf')))
      .load();
  await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      ))
      .load();
}

Future<void> settle(WidgetTester t) async {
  try {
    await t.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 3),
    );
  } on FlutterError catch (e) {
    // Running jobs show a spinner that never settles by design.
    if (!e.message.contains('timed out')) rethrow;
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<void> mount(WidgetTester t, Scenario s, Env env) async {
  t.view.physicalSize = env.size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final built = await s.build();
  final container = ProviderContainer(overrides: built.overrides);
  addTearDown(container.dispose);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => built.screen)],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: CupertinoApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        theme: appTheme(env.dark ? Brightness.dark : Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(env.scale),
            disableAnimations: env.reduceMotion,
          ),
          child: RepaintBoundary(key: captureKey, child: child!),
        ),
      ),
    ),
  );
  await settle(t);
  if (built.after != null) {
    await built.after!(t);
    await settle(t);
  }
}

Future<void> tapText(WidgetTester t, String label) async {
  final f = find.text(label);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await settle(t);
}

Future<void> capture(WidgetTester t, String name) async {
  if (Platform.environment['ITERPREP_CAPTURE_SCREENSHOTS'] != '1') return;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(captureKey),
  );
  await t.runAsync(() async {
    final out = Directory('../tmp/stage2-screenshots/fixtures');
    await out.create(recursive: true);
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('${out.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

FakeOnboardingRepository career() =>
    FakeOnboardingRepository()..current = l.goal;

// ---- scenario builders ----------------------------------------------------

Future<Built> assessment({
  String status = 'ACTIVE',
  bool results = false,
}) async {
  final repo = a.FixtureRepository();
  final raw = Map<String, dynamic>.from(
    a.contract()[results ? 'completed_unpublished' : 'active'] as Map,
  );
  if (results) {
    raw['result_available'] = true;
    raw['results'] = [
      {
        'skill_id': 'skill',
        'status': 'BELOW',
        'evidence_count': 3,
        'theta_hat': -0.3,
        'posterior_sd': 0.4,
      },
    ];
  } else {
    raw['status'] = status;
  }
  repo.value = ApiAssessmentRepository.parse(raw);
  return Built(const AssessmentScreen(), [
    careerRepositoryProvider.overrideWithValue(career()),
    assessmentRepositoryProvider.overrideWithValue(repo),
  ]);
}

Future<Built> competency(CompetencyProfile value) async {
  final repo = c.ProfileFixture()..value = value;
  return Built(const CompetencyScreen(), [
    careerRepositoryProvider.overrideWithValue(career()),
    competencyRepositoryProvider.overrideWithValue(repo),
  ]);
}

Future<Built> learning(
  void Function(l.LearningFake) arrange, {
  bool agent = false,
}) async {
  final repo = l.LearningFake();
  arrange(repo);
  final auth = FakeAuthRepository()..signedIn();
  addTearDown(auth.dispose);
  return Built(LearningScreen(agent: agent), [
    learningRepositoryProvider.overrideWithValue(repo),
    careerRepositoryProvider.overrideWithValue(career()),
    authRepositoryProvider.overrideWithValue(auth),
  ]);
}

List<Override> apiOverrides(p.PracticeHarness h) => [
  careerRepositoryProvider.overrideWithValue(career()),
  apiClientProvider.overrideWithValue(h.api),
  preferencesProvider.overrideWithValue(h.preferences),
  authRepositoryProvider.overrideWithValue(h.auth),
];

Future<Built> practice({String state = 'ISSUED', bool hint = false}) async {
  final h = await p.harness();
  await h.seed(state: state);
  return Built(
    PracticeScreen(
      planId: p.scope.planId,
      taskId: p.scope.taskId,
      sourceGoal: p.scope.goalId,
    ),
    [
      ...apiOverrides(h),
      practiceRepositoryProvider.overrideWithValue(h.repository()),
      practiceClockProvider.overrideWithValue(() => p.now),
    ],
    hint ? (t) => tapText(t, 'Xem gợi ý từ nguồn') : null,
  );
}

List<Override> loopOverrides(r.LoopHarness h) => [
  ...apiOverrides(h.h),
  reassessmentRepositoryProvider.overrideWithValue(h.repository()),
  learningRepositoryProvider.overrideWithValue(
    ApiLearningRepository(
      h.h.api,
      LearningJournal(h.h.preferences, 'learner-1'),
    ),
  ),
];

Future<Built> reassessment({required bool completed}) async {
  final h = await r.loopHarness();
  await h.pin(state: completed ? 'COMPLETED' : 'ACTIVE');
  return Built(
    ReassessmentScreen(
      planId: r.loopScope.planId,
      taskId: r.loopScope.taskId,
      sourceGoal: r.loopScope.goalId,
      baselineId: r.loopScope.baselineId,
    ),
    loopOverrides(h),
  );
}

Future<Built> history({bool select = false}) async {
  final h = await r.loopHarness();
  h.add(state: 'COMPLETED', mode: 'INITIAL', id: 1);
  h.add(state: 'COMPLETED');
  return Built(
    const HistoryScreen(),
    loopOverrides(h),
    select
        ? (t) async {
            final f = find.byKey(
              ValueKey('assessment-history-${r.fixtureId(70)}'),
            );
            await t.ensureVisible(f);
            await settle(t);
            await t.tap(f);
          }
        : null,
  );
}

CompetencyProfile mixedProfile() => const CompetencyProfile(
  availability: CompetencyAvailability.published,
  assessmentId: 'fixture',
  skills: [
    CompetencySkill(
      id: 'a',
      name: 'Python cơ bản',
      status: 'MET',
      evidenceCount: 10,
      target: 0,
      theta: 0.3,
      sd: 0.4,
    ),
    CompetencySkill(
      id: 'b',
      name: 'SQL quan hệ',
      status: 'BELOW',
      evidenceCount: 12,
      target: 0.5,
      theta: -0.4,
      sd: 0.6,
    ),
    CompetencySkill(
      id: 'c',
      name: 'Thiết kế API',
      status: 'INSUFFICIENT',
      evidenceCount: 1,
      target: 0.2,
    ),
  ],
);

final scenarios = <Scenario>[
  Scenario(
    'assessment-active',
    1500,
    () => assessment(),
    marker: () => find.text('Gửi câu trả lời'),
  ),
  Scenario(
    'assessment-paused',
    1000,
    () => assessment(status: 'PAUSED'),
    marker: () => find.text('Tiếp tục đánh giá'),
  ),
  Scenario(
    'assessment-results',
    1100,
    () => assessment(results: true),
    marker: () => find.text('Chưa đạt mục tiêu'),
  ),
  Scenario(
    'competency-published',
    1500,
    () => competency(mixedProfile()),
    marker: () => find.text('Chưa đủ bằng chứng'),
  ),
  Scenario(
    'competency-stale',
    800,
    () => competency(
      const CompetencyProfile(availability: CompetencyAvailability.stale),
    ),
    marker: () => find.text('Xem hồ sơ mục tiêu hiện tại'),
  ),
  Scenario(
    'learning-job',
    1300,
    () => learning(
      (f) => f.job = LearningJob(l.fixtureId(11), 'RUNNING', 'PLAN'),
    ),
    marker: () => find.text('Đang xây dựng bản nháp'),
  ),
  Scenario(
    'learning-draft',
    3200,
    () => learning((f) => f.selected = l.planFixture()),
    marker: () => find.text('Xác nhận lộ trình'),
  ),
  Scenario(
    'learning-active',
    3000,
    () => learning((f) => f.active = l.planFixture(state: 'ACTIVE')),
    marker: () => find.text('Lộ trình đang học'),
  ),
  Scenario(
    'ai-agent',
    1100,
    () => learning((_) {}, agent: true),
    marker: () => find.text('Yêu cầu tạo lộ trình AI'),
  ),
  Scenario(
    'practice-question',
    1900,
    () => practice(),
    marker: () => find.text('Gửi đáp án luyện tập'),
  ),
  Scenario(
    'practice-hint',
    2200,
    () => practice(hint: true),
    marker: () => find.textContaining('Trích nguồn:'),
  ),
  Scenario(
    'practice-feedback',
    2400,
    () => practice(state: 'ANSWERED'),
    marker: () => find.text('Feedback luyện tập'),
  ),
  Scenario(
    'reassessment-active',
    2200,
    () => reassessment(completed: false),
    marker: () => find.text('Gửi câu trả lời'),
  ),
  Scenario(
    'reassessment-comparison',
    2600,
    () => reassessment(completed: true),
    marker: () => find.text('So sánh hai lần đánh giá'),
  ),
  Scenario(
    'history-overview',
    1500,
    () => history(),
    marker: () => find.text('INITIAL'),
  ),
  Scenario(
    'history-selected',
    2400,
    () => history(select: true),
    marker: () => find.text('So sánh hai lần đánh giá'),
  ),
];

Scenario named(String n) => scenarios.firstWhere((s) => s.name == n);

void main() {
  setUpAll(loadFonts);

  final variants = <String, Env>{
    'light': const Env(),
    'dark': const Env(dark: true),
    'narrow-320': const Env(size: Size(320, 740), scale: 1.3),
    'landscape': const Env(size: Size(844, 390), dark: true),
    'large-text-2x': const Env(scale: 2.0),
    'reduced-motion': const Env(reduceMotion: true, dark: true),
  };

  group('all learner workflows render without layout errors', () {
    for (final s in scenarios) {
      for (final v in variants.entries) {
        testWidgets('${s.name} · ${v.key}', (t) async {
          await mount(t, s, v.value);
          expect(s.marker!(), findsWidgets);
          expect(t.takeException(), isNull);
        });
      }
    }
  });

  group('server-only numbers', () {
    for (final name in [
      'competency-published',
      'learning-active',
      'reassessment-comparison',
      'history-selected',
    ]) {
      testWidgets('$name shows no invented percentage', (t) async {
        await mount(t, named(name), const Env());
        // Prose may say "không phải phần trăm"; a digit followed by % never.
        expect(find.textContaining(RegExp(r'\d\s*%')), findsNothing);
      });
    }
    testWidgets('AI Agent is a scoped workflow without a free-text prompt', (
      t,
    ) async {
      await mount(t, named('ai-agent'), const Env());
      expect(find.byType(CupertinoTextField), findsNothing);
    });
  });

  group('selection, code and motion', () {
    testWidgets('assessment choices are selectable cards with a code panel', (
      t,
    ) async {
      await mount(t, named('assessment-active'), const Env());
      expect(find.byType(CodePanel), findsOneWidget);
      expect(find.byType(ChoiceCard), findsNWidgets(2));
      ChoiceCard card(String id) =>
          t.widget<ChoiceCard>(find.byKey(ValueKey('assessment-choice-$id')));
      expect(card('option-y').selected, isFalse);
      await tapText(t, 'Phương án thứ hai');
      expect(card('option-y').selected, isTrue);
      expect(card('option-x').selected, isFalse);
      final submit = t.widget<CupertinoButton>(
        find.widgetWithText(CupertinoButton, 'Gửi câu trả lời'),
      );
      expect(submit.onPressed, isNotNull);
    });
    testWidgets('lifecycle controls sit apart from the answer action', (
      t,
    ) async {
      await mount(t, named('assessment-active'), const Env());
      expect(find.text('ĐIỀU KHIỂN PHIÊN'), findsOneWidget);
      final submitY = t.getTopLeft(find.text('Gửi câu trả lời')).dy;
      expect(t.getTopLeft(find.text('Tạm dừng')).dy, greaterThan(submitY));
      expect(t.getTopLeft(find.text('Hủy phiên')).dy, greaterThan(submitY));
    });
    testWidgets('reduced motion removes choice animation', (t) async {
      await mount(t, named('practice-question'), const Env(reduceMotion: true));
      final cards = t.widgetList<AnimatedContainer>(
        find.descendant(
          of: find.byType(ChoiceCard),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(cards, isNotEmpty);
      expect(cards.every((card) => card.duration == Duration.zero), isTrue);
    });
  });

  group('truthful states', () {
    testWidgets('competency keeps insufficient skills out of the estimate', (
      t,
    ) async {
      await mount(t, named('competency-published'), const Env());
      expect(find.text('Đạt mục tiêu'), findsOneWidget);
      expect(find.text('Chưa đạt mục tiêu'), findsOneWidget);
      expect(find.text('Chưa đủ bằng chứng'), findsOneWidget);
      expect(find.text('Chưa công bố ước lượng năng lực.'), findsOneWidget);
    });
    testWidgets('comparison discloses uncertainty and limits', (t) async {
      await mount(t, named('reassessment-comparison'), const Env());
      expect(find.textContaining('độ bất định'), findsWidgets);
      expect(find.textContaining('Không có phần trăm'), findsOneWidget);
      expect(find.textContaining('logit'), findsWidgets);
    });
    testWidgets('history tells INITIAL and REASSESS apart with dates', (
      t,
    ) async {
      await mount(t, named('history-overview'), const Env());
      expect(find.text('INITIAL'), findsOneWidget);
      expect(find.text('REASSESS'), findsOneWidget);
      expect(find.text('Đánh giá ban đầu'), findsOneWidget);
      expect(find.text('Đánh giá lại'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'Bắt đầu: \d{2}/\d{2}/\d{4} · ')),
        findsNWidgets(2),
      );
    });
    testWidgets('draft plan asks for an explicit learner confirmation', (
      t,
    ) async {
      await mount(t, named('learning-draft'), const Env());
      expect(find.text('XÁC NHẬN CỦA NGƯỜI HỌC'), findsOneWidget);
      expect(find.text('Từ chối bản nháp'), findsOneWidget);
      expect(find.text('NGUỒN THAM KHẢO'), findsNothing);
      final details = find.textContaining('Lý do & nguồn').first;
      await t.ensureVisible(details);
      await t.pumpAndSettle();
      await t.tap(details);
      await t.pumpAndSettle();
      expect(find.textContaining('Phiên bản nguồn:'), findsWidgets);
      expect(find.textContaining('Trích đoạn:'), findsWidgets);
    });
  });

  group('screenshots', () {
    for (final s in scenarios) {
      for (final dark in [false, true]) {
        testWidgets('${s.name} ${dark ? 'dark' : 'light'}', (t) async {
          await mount(t, s, Env(dark: dark, size: Size(430, s.tall)));
          await capture(t, '${s.name}-${dark ? 'dark' : 'light'}');
        });
      }
    }
    final extras = <(String, String, Env)>[
      (
        'competency-published',
        'narrow-320-competency-dark',
        const Env(dark: true, size: Size(320, 2000), scale: 1.3),
      ),
      (
        'reassessment-comparison',
        'narrow-320-comparison-light',
        const Env(size: Size(320, 3000), scale: 1.3),
      ),
      (
        'assessment-active',
        'large-text-2x-assessment-light',
        const Env(size: Size(390, 2600), scale: 2.0),
      ),
      (
        'learning-draft',
        'large-text-2x-learning-dark',
        const Env(dark: true, size: Size(390, 7000), scale: 2.0),
      ),
      (
        'practice-question',
        'reduced-motion-practice-light',
        const Env(reduceMotion: true, size: Size(430, 1900)),
      ),
    ];
    for (final (scenario, file, env) in extras) {
      testWidgets(file, (t) async {
        await mount(t, named(scenario), env);
        await capture(t, file);
      });
    }
  });
}

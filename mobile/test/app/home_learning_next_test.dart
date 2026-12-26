import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/home/presentation/home_screen.dart';
import 'package:iterprep/features/home/presentation/home_dashboard_providers.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/learning_providers.dart';

import '../features/learning/learning_test_support.dart';
import '../support/fake_onboarding_repository.dart';

Future<GoRouter> mount(
  WidgetTester t,
  LearningFake learning, {
  bool signedIn = true,
}) async {
  final career = FakeOnboardingRepository()..current = goal;
  final container = ProviderContainer(
    overrides: [
      homeCurrentAssessmentProvider.overrideWith((ref) async => null),
      homeRecentAssessmentsProvider.overrideWith((ref) async => const []),
      careerRepositoryProvider.overrideWithValue(career),
      learningRepositoryProvider.overrideWithValue(learning),
      apiUserIdProvider.overrideWithValue(
        signedIn ? 'synthetic-learner' : null,
      ),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
      for (final path in [
        '/learning',
        '/ai',
        '/practice/:plan/:task',
        '/reassessment/:plan/:task',
      ])
        GoRoute(
          path: path,
          builder: (_, _) => const Text('Verified destination'),
        ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: CupertinoApp.router(
        routerConfig: router,
        theme: appTheme(Brightness.light),
      ),
    ),
  );
  await t.pumpAndSettle();
  return router;
}

Future<void> tapAction(WidgetTester t, String label) async {
  final action = find.text(label);
  await t.ensureVisible(action);
  await t.pumpAndSettle();
  await t.tap(action);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'skipped tasks are not offered as the next step or called completed',
    (t) async {
      final raw = learningFixture()['active'];
      for (final task in raw['tasks']) {
        task['status'] = 'SKIPPED';
      }
      final repo = LearningFake()
        ..active = ApiLearningRepository.parsePlan(raw);
      await mount(t, repo);
      expect(find.text('Tiếp tục học'), findsNothing);
      expect(find.text('Các bước học đã hoàn thành'), findsNothing);
      expect(find.text('Kiểm tra bước học hiện tại'), findsOneWidget);
      expect(find.text('0/${repo.active!.tasks.length}'), findsOneWidget);
      expect(repo.commands, isEmpty);
    },
  );

  for (final type in ['PRACTICE', 'REASSESS']) {
    testWidgets('Home links exact next $type task without starting it', (
      t,
    ) async {
      final raw = learningFixture()['active'];
      raw['tasks'][1]['task_type'] = type;
      final repo = LearningFake()
        ..active = ApiLearningRepository.parsePlan(raw);
      final router = await mount(t, repo),
          plan = repo.active!,
          task = repo.active!.tasks[1];
      expect(find.text(task.title), findsOneWidget);
      final completed = plan.tasks
          .where((task) => task.status == 'COMPLETED')
          .length;
      expect(find.text('$completed/${plan.tasks.length}'), findsOneWidget);
      expect(find.text(plan.tasks.first.title), findsNothing);
      await tapAction(t, 'Tiếp tục học');
      expect(
        router.state.uri.path,
        '/${type == 'REASSESS' ? 'reassessment' : 'practice'}/${plan.id}/${task.id}',
      );
      expect(router.state.uri.queryParameters['goal'], goal.id);
      if (type == 'REASSESS') {
        expect(router.state.uri.queryParameters['baseline'], plan.assessmentId);
      }
      expect(repo.commands, isEmpty);
      expect(repo.writes, isEmpty);
    });
  }
  testWidgets('Home pending operation takes priority over an active task', (
    t,
  ) async {
    final repo = LearningFake()..active = planFixture(state: 'ACTIVE');
    repo.pending(attempts: 2);
    final router = await mount(t, repo);
    expect(find.text('Tiếp tục học'), findsNothing);
    await tapAction(t, 'Xem trạng thái học');
    expect(router.state.uri.path, '/learning');
    expect(repo.checkpoints[goal.id]!.attempts, 2);
    expect(repo.commands, isEmpty);
    expect(repo.writes, isEmpty);
  });
  testWidgets('Home routes stale plans to recovery without suggesting a task', (
    t,
  ) async {
    final repo = LearningFake()
      ..active = planFixture(state: 'ACTIVE', usable: false);
    final router = await mount(t, repo);
    expect(find.text('Tiếp tục học'), findsNothing);
    final done = repo.active!.tasks
        .where((task) => task.status == 'COMPLETED')
        .length;
    expect(find.text('Cập nhật'), findsOneWidget);
    expect(find.text('$done/${repo.active!.tasks.length}'), findsNothing);
    await tapAction(t, 'Xem lộ trình');
    expect(router.state.uri.path, '/learning');
    expect(repo.commands, isEmpty);
  });
  testWidgets('signed-out Home does not load or expose learning tasks', (
    t,
  ) async {
    final repo = LearningFake()..active = planFixture(state: 'ACTIVE');
    await mount(t, repo, signedIn: false);
    expect(repo.loads, 0);
    expect(find.text(repo.active!.tasks.last.title), findsNothing);
  });
  testWidgets('Home does not count or expose tasks from another goal', (
    t,
  ) async {
    final raw = learningFixture()['active'];
    raw['goal_id'] = fixtureId(99);
    final repo = LearningFake()..active = ApiLearningRepository.parsePlan(raw);
    await mount(t, repo);
    expect(find.text('Xem lại'), findsOneWidget);
    for (final task in repo.active!.tasks) {
      expect(find.text(task.title), findsNothing);
    }
    expect(repo.commands, isEmpty);
    expect(repo.writes, isEmpty);
  });
}

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/competency/competency_providers.dart';
import 'package:iterprep/features/competency/domain/competency_profile.dart';
import 'package:iterprep/features/competency/domain/competency_repository.dart';
import 'package:iterprep/features/competency/presentation/competency_routes.dart';
import 'package:iterprep/features/assessment/assessment.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/presentation/assessment_screen.dart';

import '../../support/fake_onboarding_repository.dart';
import '../assessment/assessment_test.dart' as assessment_fixture;
import 'competency_api_test.dart' show goal, fixture;

class ProfileFixture implements CompetencyRepository {
  CompetencyProfile value = published();
  Object? error;
  Completer<CompetencyProfile>? pending;
  final goals = <String?>[];
  @override
  Future<CompetencyProfile> load(CareerGoal g) async {
    goals.add(g.id);
    if (error != null) throw error!;
    return pending?.future ?? value;
  }
}

CompetencyProfile published() => const CompetencyProfile(
  availability: CompetencyAvailability.published,
  assessmentId: '00000000-0000-4000-8000-000000000001',
  skills: [
    CompetencySkill(
      id: 'python',
      name: 'Python cơ bản',
      status: 'MET',
      evidenceCount: 10,
      target: 0,
      theta: 0.3,
      sd: 0.4,
    ),
    CompetencySkill(
      id: 'sql',
      name: 'SQL quan hệ',
      status: 'BELOW',
      evidenceCount: 12,
      target: 0.5,
      theta: -0.4,
      sd: 0.6,
    ),
  ],
);

class Mounted {
  Mounted(this.container, this.router, this.career);
  final ProviderContainer container;
  final GoRouter router;
  final FakeOnboardingRepository career;
}

Future<Mounted> mount(
  WidgetTester t,
  ProfileFixture repo, {
  bool dark = false,
  Size size = const Size(390, 844),
  double textScale = 1,
  String route = '/competency',
  CareerGoal? selected = goal,
  assessment_fixture.FixtureRepository? assessment,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final career = FakeOnboardingRepository()..current = selected;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      competencyRepositoryProvider.overrideWithValue(repo),
      if (assessment != null)
        assessmentRepositoryProvider.overrideWithValue(assessment),
    ],
  );
  final router = GoRouter(
    initialLocation: route,
    routes: [
      ...competencyRoutes(),
      GoRoute(
        path: '/assessment',
        builder: (c, s) => assessment == null
            ? const Text('Điều kiện đánh giá')
            : const AssessmentScreen(),
      ),
      GoRoute(
        path: '/learning',
        builder: (c, s) =>
            Text('Không gian học ${s.uri.queryParameters['goal']}'),
      ),
      GoRoute(
        path: '/goal',
        builder: (c, s) => const Text('Chọn mục tiêu nghề nghiệp'),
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
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: RepaintBoundary(
            key: const ValueKey('competency-capture'),
            child: child!,
          ),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  return Mounted(c, router, career);
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'published plot describes one SD without invented confidence or percentages',
    (t) async {
      await mount(t, ProfileFixture());
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ability-uncertainty-plot')),
        findsNWidgets(2),
      );
      await tap(t, 'Cách đọc kết quả');
      expect(find.textContaining('không phải khoảng tin cậy'), findsOneWidget);
      expect(find.text('Ước lượng hiện tại: -0.40'), findsOneWidget);
      expect(find.text('Độ bất định (SD): 0.60'), findsOneWidget);
    },
  );
  testWidgets('insufficient published skill cannot acquire an ability plot', (
    t,
  ) async {
    final r = ProfileFixture()
      ..value = const CompetencyProfile(
        availability: CompetencyAvailability.published,
        assessmentId: 'synthetic-assessment',
        skills: [
          CompetencySkill(
            id: 'python',
            name: 'Python',
            status: 'INSUFFICIENT',
            evidenceCount: 0,
            target: 0,
            theta: 1,
            sd: .1,
          ),
        ],
      );
    await mount(t, r);
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ability-uncertainty-plot')),
      findsNothing,
    );
    expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
    expect(
      find.textContaining('chưa đủ bằng chứng để kết luận'),
      findsOneWidget,
    );
  });

  testWidgets(
    'published skills show stored target, theta, SD and evidence without percentage',
    (t) async {
      await mount(t, ProfileFixture());
      await t.pumpAndSettle();
      expect(find.text('Đạt mục tiêu'), findsOneWidget);
      expect(find.text('Chưa đạt mục tiêu'), findsOneWidget);
      expect(find.text('Ước lượng hiện tại: -0.40'), findsOneWidget);
      expect(find.text('Độ bất định (SD): 0.60'), findsOneWidget);
      expect(find.text('Mục tiêu đã công bố: 0.50'), findsOneWidget);
      expect(find.text('12 lượt trả lời làm bằng chứng'), findsOneWidget);
      expect(find.text('SQL quan hệ'), findsOneWidget);
      expect(find.text('Cần củng cố: SQL quan hệ.'), findsOneWidget);
      expect(find.text('Python cơ bản'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      await tap(t, 'Cách đọc kết quả');
      expect(find.textContaining('chưa có nhận định cụ thể'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final state in [
    CompetencyAvailability.empty,
    CompetencyAvailability.insufficient,
    CompetencyAvailability.stale,
  ]) {
    testWidgets('$state hides numbers and offers explicit next step', (
      t,
    ) async {
      final r = ProfileFixture()
        ..value = CompetencyProfile(availability: state);
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
      expect(find.textContaining('Mục tiêu đã công bố:'), findsNothing);
      expect(
        find.text(
          state == CompetencyAvailability.stale
              ? 'Xem hồ sơ mục tiêu hiện tại'
              : 'Xem điều kiện đánh giá',
        ),
        findsOneWidget,
      );
    });
  }
  testWidgets(
    'loading never flashes previous values and manual reload recovers errors',
    (t) async {
      final r = ProfileFixture()..pending = Completer<CompetencyProfile>();
      await mount(t, r);
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
      r.error = const ApiFailure('PRIVATE INTERNAL');
      r.pending!.completeError(r.error!);
      await t.pumpAndSettle();
      expect(find.textContaining('Chưa tải được hồ sơ'), findsOneWidget);
      expect(find.textContaining('PRIVATE'), findsNothing);
      r.error = null;
      r.pending = null;
      await tap(t, 'Tải lại hồ sơ');
      expect(find.text('Đạt mục tiêu'), findsOneWidget);
    },
  );
  for (final status in [401, 403]) {
    testWidgets('permission $status withholds all result data', (t) async {
      final r = ProfileFixture()
        ..error = ApiFailure('SECRET', statusCode: status);
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.textContaining('quyền truy cập'), findsOneWidget);
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
    });
  }
  testWidgets('missing goal offers selection without loading results', (
    t,
  ) async {
    final r = ProfileFixture();
    await mount(t, r, selected: null);
    await t.pumpAndSettle();
    expect(r.goals, isEmpty);
    await tap(t, 'Chọn mục tiêu');
    expect(find.text('Chọn mục tiêu nghề nghiệp'), findsOneWidget);
  });
  testWidgets(
    'current-goal refresh failure cannot display cached local results',
    (t) async {
      final r = ProfileFixture();
      final m = await mount(t, r);
      await t.pumpAndSettle();
      m.career.failRead = true;
      m.container.invalidate(goalRefreshProvider);
      await t.pumpAndSettle();
      expect(
        find.textContaining('Chưa tải được mục tiêu hiện tại'),
        findsOneWidget,
      );
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
    },
  );
  testWidgets(
    'old-goal result link exits to current goal without auto assessment',
    (t) async {
      final r = ProfileFixture();
      final m = await mount(
        t,
        r,
        route: '/competency?goal=old-goal&assessment=old-result',
      );
      await t.pumpAndSettle();
      expect(r.goals, isEmpty);
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
      await tap(t, 'Xem hồ sơ mục tiêu hiện tại');
      expect(m.router.state.uri.path, '/competency');
      expect(find.text('Đạt mục tiêu'), findsOneWidget);
    },
  );
  testWidgets(
    'superseded assessment link does not silently show a different result',
    (t) async {
      await mount(
        t,
        ProfileFixture(),
        route: '/competency?goal=${goal.id}&assessment=old-result',
      );
      await t.pumpAndSettle();
      expect(find.text('Xem hồ sơ mục tiêu hiện tại'), findsOneWidget);
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
    },
  );
  testWidgets('late old-goal data cannot cross goal changes', (t) async {
    final r = ProfileFixture()..pending = Completer<CompetencyProfile>();
    final old = r.pending!;
    final m = await mount(t, r);
    r.pending = null;
    r.value = const CompetencyProfile(
      availability: CompetencyAvailability.empty,
    );
    await m.container
        .read(goalProvider.notifier)
        .save(
          const CareerGoal(
            id: 'new-goal',
            frameworkId: 'new-framework',
            version: 2,
            role: 'Mobile Developer',
            level: 'Fresher',
            technology: 'Flutter',
          ),
        );
    await t.pumpAndSettle();
    old.complete(published());
    await t.pumpAndSettle();
    expect(find.text('Mobile Developer'), findsOneWidget);
    expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
  });
  testWidgets('learning navigation is explicit and creates no AI request', (
    t,
  ) async {
    final r = ProfileFixture();
    final m = await mount(t, r);
    await t.pumpAndSettle();
    await tap(t, 'Đến không gian học');
    expect(m.router.state.uri.path, '/learning');
    expect(m.router.state.uri.queryParameters, {
      'goal': goal.id,
      'assessment': published().assessmentId,
    });
    expect(r.goals.length, 1);
  });
  testWidgets(
    'completed assessment navigates with exact goal and assessment IDs',
    (t) async {
      final a = assessment_fixture.FixtureRepository()
        ..value = ApiAssessmentRepository.parse(fixture()['result']);
      final m = await mount(
        t,
        ProfileFixture(),
        route: '/assessment',
        assessment: a,
      );
      await t.pumpAndSettle();
      await tap(t, 'Xem hồ sơ năng lực');
      expect(m.router.state.uri.queryParameters, {
        'goal': goal.id,
        'assessment': a.value!.id,
      });
      expect(find.text('Đạt mục tiêu'), findsOneWidget);
      expect(a.starts, 0);
      expect(a.answers, 0);
    },
  );
  testWidgets(
    'completed old-goal assessment remains readable without current-goal handoff',
    (t) async {
      final raw = fixture()['result'];
      raw['goal_id'] = 'old-goal';
      final a = assessment_fixture.FixtureRepository()
        ..value = ApiAssessmentRepository.parse(raw);
      final r = ProfileFixture();
      final m = await mount(t, r, route: '/assessment', assessment: a);
      await t.pumpAndSettle();
      expect(find.text('Đã hoàn tất phiên'), findsOneWidget);
      expect(find.text('Xem hồ sơ năng lực'), findsNothing);
      expect(find.text('Xem bước ôn tập'), findsNothing);
      expect(m.router.state.uri.path, '/assessment');
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
      expect(r.goals, isEmpty);
      expect(a.starts, 0);
      expect(a.value!.goalId, 'old-goal');
    },
  );
  testWidgets(
    'per-skill insufficient evidence never displays prior as measured',
    (t) async {
      final r = ProfileFixture()
        ..value = const CompetencyProfile(
          availability: CompetencyAvailability.published,
          assessmentId: 'test',
          skills: [
            CompetencySkill(
              id: 'a',
              name: 'Kỹ năng thiếu bằng chứng',
              status: 'INSUFFICIENT',
              evidenceCount: 0,
              target: 0,
              theta: 9,
              sd: 9,
            ),
          ],
        );
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.text('Chưa đủ bằng chứng'), findsOneWidget);
      expect(find.textContaining('Ước lượng hiện tại:'), findsNothing);
    },
  );
  testWidgets(
    'available estimate with missing uncertainty is labeled explicitly',
    (t) async {
      final r = ProfileFixture()
        ..value = const CompetencyProfile(
          availability: CompetencyAvailability.published,
          assessmentId: 'test',
          skills: [
            CompetencySkill(
              id: 'a',
              name: 'Kỹ năng',
              status: 'MET',
              evidenceCount: 5,
              target: 0,
              theta: 0.3,
            ),
          ],
        );
      await mount(t, r);
      await t.pumpAndSettle();
      expect(find.text('Ước lượng hiện tại: 0.30'), findsOneWidget);
      expect(find.text('Chưa có độ bất định để hiển thị.'), findsOneWidget);
      expect(find.textContaining('Độ bất định (SD):'), findsNothing);
    },
  );
  for (final scenario
      in <({List<String> statuses, bool met, bool insufficient})>[
        (statuses: ['MET', 'MET'], met: true, insufficient: false),
        (
          statuses: ['INSUFFICIENT', 'INSUFFICIENT'],
          met: false,
          insufficient: true,
        ),
        (statuses: ['MET', 'INSUFFICIENT'], met: false, insufficient: true),
        (statuses: ['BELOW', 'INSUFFICIENT'], met: false, insufficient: true),
        (statuses: [], met: false, insufficient: false),
      ]) {
    final statuses = scenario.statuses;
    testWidgets('summary conclusion respects exact evidence states $statuses', (
      t,
    ) async {
      final repo = ProfileFixture()
        ..value = CompetencyProfile(
          availability: CompetencyAvailability.published,
          assessmentId: 'presentation-fixture',
          skills: [
            for (var i = 0; i < statuses.length; i++)
              CompetencySkill(
                id: 'skill-$i',
                name: 'Kỹ năng $i',
                status: statuses[i],
                evidenceCount: statuses[i] == 'INSUFFICIENT' ? 0 : 5,
                target: 0,
                theta: statuses[i] == 'INSUFFICIENT' ? null : 0.3,
                sd: statuses[i] == 'INSUFFICIENT' ? null : 0.4,
              ),
          ],
        );
      await mount(t, repo);
      await t.pumpAndSettle();
      expect(
        find.text('Các kỹ năng trong kết quả này đã đạt mục tiêu công bố.'),
        scenario.met ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(
          'Một số kỹ năng chưa đủ bằng chứng để kết luận đạt hay chưa đạt mục tiêu. Các kỹ năng đã đạt không thay thế bằng chứng còn thiếu.',
        ),
        scenario.insufficient ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Chưa có kết quả kỹ năng để kết luận.'),
        statuses.isEmpty ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Đạt mục tiêu'),
        findsNWidgets(statuses.where((s) => s == 'MET').length),
      );
      expect(
        find.text('Chưa đủ bằng chứng'),
        findsNWidgets(statuses.where((s) => s == 'INSUFFICIENT').length),
      );
      expect(t.takeException(), isNull);
    });
  }
  for (final size in [
    const Size(320, 740),
    const Size(844, 390),
    const Size(1024, 768),
  ]) {
    testWidgets('responsive $size and enlarged text has no overflow', (
      t,
    ) async {
      await mount(t, ProfileFixture(), size: size, textScale: 1.5);
      await t.pumpAndSettle();
      await tap(t, 'Đến không gian học');
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('synthetic light and dark review screenshots', (t) async {
    final loader = FontLoader('GoogleSans')
      ..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'));
    await loader.load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
    final output = Directory('../tmp/9b2-screenshots');
    await t.runAsync(() => output.create(recursive: true));
    for (final dark in [false, true]) {
      await mount(t, ProfileFixture(), dark: dark, size: const Size(430, 1850));
      await t.pumpAndSettle();
      final b = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('competency-capture')),
      );
      await t.runAsync(() async {
        final image = await b.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        expect(data!.lengthInBytes, greaterThan(1000));
        await File('${output.path}/competency-${dark ? "dark" : "light"}.png')
            .writeAsBytes(data.buffer.asUint8List());
        image.dispose();
      });
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    }
  });
}

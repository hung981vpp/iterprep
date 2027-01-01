import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:iterprep/core/theme/app_theme.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assessment/assessment.dart';
import 'package:iterprep/features/assessment/data/api_assessment_repository.dart';
import 'package:iterprep/features/assessment/domain/assessment_session.dart';
import 'package:iterprep/features/assessment/domain/reassessment.dart';
import 'package:iterprep/features/assessment/presentation/assessment_screen.dart';
import 'package:iterprep/features/assessment/presentation/session_controller.dart';
import 'package:iterprep/features/career/career.dart';

import '../../support/api_adapter.dart';
import '../../support/fake_auth_repository.dart';
import '../../support/fake_onboarding_repository.dart';

Map<String, dynamic> contract() => jsonDecode(
  File('test/fixtures/assessment_contract.json').readAsStringSync(),
) as Map<String, dynamic>;
const goal = CareerGoal(
  id: '00000000-0000-4000-8000-000000000002',
  role: 'Backend Developer',
  level: 'Fresher',
  technology: 'Python',
);

class FixtureRepository implements AssessmentRepository {
  @override
  Future<AssessmentHistoryEntry> identity(AssessmentSession s) async =>
      AssessmentHistoryEntry(
        s.id,
        'INITIAL',
        null,
        s.status,
        DateTime.utc(2026),
        null,
      );
  AssessmentSession? value;
  bool ready = true, failCurrent = false, failAnswer = false;
  String readinessCode = 'ready';
  String? rejection, startRejection, transitionRejection;
  int? answerFailureStatus;
  int currentReads = 0, readinessReads = 0;
  int starts = 0, answers = 0;
  Completer<AssessmentSession>? wait;
  final keys = <String>[], options = <String>[];
  @override
  Future<AssessmentReadiness> readiness(CareerGoal g) async {
    readinessReads++;
    return AssessmentReadiness(
      ready: ready,
      reason: ready ? 'Sẵn sàng' : 'Chưa đủ câu hỏi độc lập.',
      code: readinessCode,
    );
  }

  @override
  Future<Map<String, String>> skillNames(String id) async => {};
  @override
  Future<AssessmentSession?> current() async {
    currentReads++;
    if (failCurrent) throw const ApiFailure('Chưa kết nối được máy chủ.');
    return value;
  }

  @override
  Future<AssessmentSession> get(String id) async => value!;
  @override
  Future<AssessmentSession> start(String goalId, String key) async {
    starts++;
    if (startRejection != null) {
      if (startRejection == 'assessment_already_open') {
        value = ApiAssessmentRepository.parse(contract()['active']);
      } else {
        ready = false;
      }
      throw ApiFailure(
        'Yêu cầu bị từ chối.',
        code: startRejection,
        statusCode: 409,
      );
    }
    value = ApiAssessmentRepository.parse(contract()['active']);
    return value!;
  }

  @override
  Future<AssessmentSession> answer(
    String id,
    String item,
    String option,
    String key,
  ) async {
    answers++;
    keys.add(key);
    options.add(option);
    if (wait != null) return wait!.future;
    if (rejection != null) {
      value = ApiAssessmentRepository.parse(
        contract()["completed_unpublished"],
      );
      throw ApiFailure("Đã hết hạn.", code: rejection, statusCode: 409);
    }
    if (failAnswer) {
      throw ApiFailure('Mất kết nối.', statusCode: answerFailureStatus);
    }
    final ack = value!;
    value = ApiAssessmentRepository.parse(contract()['completed_unpublished']);
    return ack; // Deliberately old immutable receipt; GET must supply current state.
  }

  @override
  Future<AssessmentSession> transition(
    String id,
    String action,
    String key,
  ) async {
    final raw = Map<String, dynamic>.from(contract()['active'] as Map);
    if (transitionRejection != null) {
      value = ApiAssessmentRepository.parse(raw);
      throw ApiFailure(
        'Phiên đã thay đổi.',
        code: transitionRejection,
        statusCode: 409,
      );
    }
    raw['status'] = switch (action) {
      'pause' => 'PAUSED',
      'resume' => 'ACTIVE',
      'cancel' => 'CANCELLED',
      _ => 'COMPLETED',
    };
    if (action == 'cancel') raw['current_item'] = null;
    value = ApiAssessmentRepository.parse(raw);
    return value!;
  }
}

Future<ProviderContainer> mount(
  WidgetTester t,
  FixtureRepository repo, {
  bool dark = false,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final career = FakeOnboardingRepository()..current = goal;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      assessmentRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: CupertinoApp(
        theme: appTheme(dark ? Brightness.dark : Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: const RepaintBoundary(
          key: ValueKey('assessment-capture'),
          child: AssessmentScreen(),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return c;
}

Future<void> tap(WidgetTester t, String label) async {
  final text = find.text(label);
  final f = text.evaluate().isNotEmpty ? text : find.bySemanticsLabel(label);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Exploratory observations show counts without ability conclusions',
    (t) async {
      final raw = Map<String, dynamic>.from(
        contract()['completed_unpublished'] as Map,
      );
      raw['measurement_mode'] = 'EXPLORATORY';
      raw['result_available'] = false;
      raw['exploratory_summary'] = [
        {'skill_id': 'skill', 'answered': 2, 'correct': 1},
      ];
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(raw);
      await mount(t, repo);
      expect(find.text('1/2 câu đúng trong bài thăm dò'), findsOneWidget);
      expect(find.text('Đạt mục tiêu'), findsNothing);
      expect(find.text('Chưa đạt mục tiêu'), findsNothing);
      expect(find.text('Xem hồ sơ năng lực'), findsNothing);
      expect(find.textContaining('Ước lượng:'), findsNothing);
      raw['exploratory_summary'][0]['correct'] = 3;
      expect(() => ApiAssessmentRepository.parse(raw), throwsFormatException);
    },
  );

  test(
    'safe parser preserves stable option IDs and withholds unpublished results',
    () {
      final raw = Map<String, dynamic>.from(contract()['active'] as Map);
      final s = ApiAssessmentRepository.parse(raw);
      expect(s.question!.options.map((o) => o.id), ['option-x', 'option-y']);
      raw['results'] = [
        {'status': 'MET', 'theta_hat': 999},
      ];
      expect(ApiAssessmentRepository.parse(raw).results, isEmpty);
      raw['status'] = 'UNKNOWN';
      expect(() => ApiAssessmentRepository.parse(raw), throwsFormatException);
    },
  );
  test('duplicate option IDs and nonfinite published result are rejected', () {
    final raw = Map<String, dynamic>.from(contract()['active'] as Map);
    raw['current_item']['options'][1]['id'] = 'option-x';
    expect(() => ApiAssessmentRepository.parse(raw), throwsFormatException);
    final done = Map<String, dynamic>.from(
      contract()['completed_unpublished'] as Map,
    );
    done['result_available'] = true;
    done['results'] = [
      {
        'skill_id': 'skill',
        'evidence_count': 2,
        'status': 'MET',
        'theta_hat': double.infinity,
        'posterior_sd': 1.0,
      },
    ];
    expect(() => ApiAssessmentRepository.parse(done), throwsFormatException);
  });
  test(
    'API uses existing paths, backend option IDs and exact idempotency key',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final adapter = ApiAdapter(
        (r) => r.path.endsWith('/assessments')
            ? jsonResponse([
                {
                  'id': contract()['active']['id'],
                  'mode': 'INITIAL',
                  'baseline_id': null,
                  'status': 'ACTIVE',
                  'created_at': '2026-01-01T00:00:00Z',
                },
              ])
            : jsonResponse(contract()['active']),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://synthetic.example/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final repo = ApiAssessmentRepository(
        ApiClient(dio, auth, auth.sessionUserId),
      );
      await repo.answer(
        contract()['active']['id'] as String,
        'item',
        'option-y',
        'fixed-key',
      );
      final r = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(
        r.uri.path,
        '/v1/assessments/${contract()['active']['id']}/answers',
      );
      expect(r.data, {'item_id': 'item', 'option_id': 'option-y'});
      expect(r.headers['Idempotency-Key'], 'fixed-key');
      expect(r.data.toString(), isNot(contains('is_correct')));
    },
  );
  for (final dark in [false, true]) {
    for (final size in [const Size(375, 812), const Size(844, 390)]) {
      testWidgets('question responsive and no answer feedback: $dark $size', (
        t,
      ) async {
        final repo = FixtureRepository()
          ..value = ApiAssessmentRepository.parse(contract()['active']);
        await mount(t, repo, dark: dark, size: size);
        expect(
          find.text('SYNTHETIC: Chọn phương án minh họa.'),
          findsOneWidget,
        );
        expect(find.text('print("synthetic")'), findsOneWidget);
        final submit = find.widgetWithText(CupertinoButton, 'Gửi câu trả lời');
        expect(t.widget<CupertinoButton>(submit).onPressed, isNull);
        await tap(t, 'Phương án thứ hai');
        await tap(t, 'Gửi câu trả lời');
        expect(repo.options, ['option-y']);
        expect(find.text('Đã hoàn tất phiên'), findsOneWidget);
        expect(
          find.textContaining('Chưa đủ điều kiện công bố'),
          findsOneWidget,
        );
        expect(find.text('Đạt mục tiêu'), findsNothing);
        expect(t.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'readiness blocks start and read errors never imply empty session',
    (t) async {
      final repo = FixtureRepository()..ready = false;
      await mount(t, repo);
      expect(
        t
            .widget<CupertinoButton>(
              find.widgetWithText(CupertinoButton, 'Đánh giá chưa mở'),
            )
            .onPressed,
        isNull,
      );
      expect(repo.starts, 0);
      repo.ready = true;
      repo.failCurrent = true;
      await tap(t, 'Tải lại trạng thái');
      expect(find.text('Chưa kết nối được máy chủ.'), findsOneWidget);
      expect(
        t
            .widget<CupertinoButton>(
              find.widgetWithText(CupertinoButton, 'Bắt đầu đánh giá'),
            )
            .onPressed,
        isNull,
      );
    },
  );
  testWidgets(
    'uncertain answer retries identical key/body and double tap cannot submit twice',
    (t) async {
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(contract()['active'])
        ..failAnswer = true;
      await mount(t, repo);
      await tap(t, 'Phương án thứ nhất');
      await tap(t, 'Gửi câu trả lời');
      expect(find.text('Thử lại yêu cầu'), findsOneWidget);
      await tap(
        t,
        'Phương án thứ hai',
      ); // disabled until uncertain call is resolved
      repo.failAnswer = false;
      await tap(t, 'Thử lại yêu cầu');
      expect(repo.keys.length, 2);
      expect(repo.keys[0], repo.keys[1]);
      expect(repo.options, ['option-x', 'option-x']);
    },
  );
  testWidgets('pause resume and cancel require server state and confirmation', (
    t,
  ) async {
    final repo = FixtureRepository()
      ..value = ApiAssessmentRepository.parse(contract()['active']);
    await mount(t, repo);
    await tap(t, 'Tạm dừng');
    expect(find.textContaining('Thời hạn của phiên'), findsOneWidget);
    await tap(t, 'Tiếp tục đánh giá');
    await tap(t, 'Hủy phiên');
    expect(find.text('Hủy phiên đánh giá?'), findsOneWidget);
    await tap(t, 'Để sau');
    expect(repo.value!.status, 'ACTIVE');
    await tap(t, 'Hủy phiên');
    await tap(t, 'Xác nhận');
    expect(repo.value!.status, 'CANCELLED');
    expect(find.text('Phiên đã hủy'), findsOneWidget);
  });
  testWidgets(
    'double submit is locked and late response cannot cross repository/session change',
    (t) async {
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(contract()['active'])
        ..wait = Completer<AssessmentSession>();
      final c = await mount(t, repo);
      final control = c.read(assessmentSessionProvider.notifier);
      final pending = control.answer('option-x');
      await t.pump();
      await control.answer('option-y');
      expect(repo.answers, 1);
      c.updateOverrides([
        careerRepositoryProvider.overrideWithValue(
          c.read(careerRepositoryProvider),
        ),
        assessmentRepositoryProvider.overrideWithValue(
          FixtureRepository()
            ..value = ApiAssessmentRepository.parse(contract()['active']),
        ),
      ]);
      await t.pump();
      repo.wait!.complete(
        ApiAssessmentRepository.parse(contract()['completed_unpublished']),
      );
      await pending;
      await t.pumpAndSettle();
      expect(c.read(assessmentSessionProvider).session!.status, 'ACTIVE');
    },
  );
  testWidgets('server readiness starts INITIAL only after explicit action', (
    t,
  ) async {
    final repo = FixtureRepository();
    await mount(t, repo);
    expect(repo.starts, 0);
    await tap(t, 'Bắt đầu đánh giá');
    expect(repo.starts, 1);
    expect(find.text('SYNTHETIC: Chọn phương án minh họa.'), findsOneWidget);
  });
  testWidgets(
    'definite expiry refreshes without retrying the rejected answer',
    (t) async {
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(contract()['active'])
        ..rejection = 'item_expired';
      await mount(t, repo);
      await tap(t, 'Phương án thứ nhất');
      await tap(t, 'Gửi câu trả lời');
      expect(repo.answers, 1);
      expect(find.text('Thử lại yêu cầu'), findsNothing);
      expect(find.text('Đã hoàn tất phiên'), findsOneWidget);
    },
  );
  testWidgets(
    'only published calibrated results display status and bounded uncertainty',
    (t) async {
      final raw = Map<String, dynamic>.from(
        contract()['completed_unpublished'] as Map,
      );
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
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(raw);
      await mount(t, repo);
      expect(find.text('Chưa đạt mục tiêu'), findsOneWidget);
      expect(find.textContaining('0.40'), findsOneWidget);
      raw['measurement_mode'] = 'EXPLORATORY';
      repo.value = ApiAssessmentRepository.parse(raw);
      await tap(t, 'Tải lại trạng thái');
      expect(find.text('Chưa đạt mục tiêu'), findsNothing);
      expect(find.textContaining('không phải mức năng lực'), findsOneWidget);
    },
  );
  testWidgets('confirmation cannot affect a replaced session', (t) async {
    final repo = FixtureRepository()
      ..value = ApiAssessmentRepository.parse(contract()['active']);
    final c = await mount(t, repo);
    await tap(t, 'Hủy phiên');
    c.updateOverrides([
      careerRepositoryProvider.overrideWithValue(
        c.read(careerRepositoryProvider),
      ),
      assessmentRepositoryProvider.overrideWithValue(
        FixtureRepository()
          ..value = ApiAssessmentRepository.parse(contract()['active']),
      ),
    ]);
    await t.pumpAndSettle();
    await tap(t, 'Xác nhận');
    expect(repo.value!.status, 'ACTIVE');
  });
  testWidgets('review captures are labeled synthetic fixture renders', (
    t,
  ) async {
    final loader = FontLoader('GoogleSans')
      ..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'));
    await loader.load();
    final output = Directory('../tmp/9b1-screenshots');
    await t.runAsync(() => output.create(recursive: true));
    for (final dark in [false, true]) {
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(contract()['active']);
      await mount(t, repo, dark: dark);
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('assessment-capture')),
      );
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        expect(bytes!.lengthInBytes, greaterThan(1000));
        await File('${output.path}/question-${dark ? "dark" : "light"}.png')
            .writeAsBytes(bytes.buffer.asUint8List());
        image.dispose();
      });
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    }
  });
  for (final code in [
    'assessment_already_open',
    'goal_not_current',
    'candidate_pool_insufficient',
    'measurement_state_invalid',
  ]) {
    testWidgets(
      'definite start rejection $code reconciles current and readiness',
      (t) async {
        final repo = FixtureRepository()..startRejection = code;
        final c = await mount(t, repo);
        final reads = repo.currentReads;
        await c.read(assessmentSessionProvider.notifier).start(goal.id!);
        await t.pumpAndSettle();
        final state = c.read(assessmentSessionProvider);
        expect(state.retryPending, isFalse);
        expect(state.needsSync, isFalse);
        expect(repo.currentReads, reads + 1);
        expect(repo.readinessReads, greaterThan(1));
        expect(repo.starts, 1);
        expect(find.text('Thử lại yêu cầu'), findsNothing);
        if (code == 'assessment_already_open') {
          expect(state.session!.status, 'ACTIVE');
        } else {
          expect(state.session, isNull);
          expect(repo.ready, isFalse);
        }
      },
    );
  }
  for (final code in [
    'assessment_not_paused',
    'assessment_not_active',
    'assessment_terminal',
  ]) {
    testWidgets('definite lifecycle rejection $code restores actual state', (
      t,
    ) async {
      final raw = Map<String, dynamic>.from(contract()['active'] as Map)
        ..['status'] = 'PAUSED';
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(raw)
        ..transitionRejection = code;
      final c = await mount(t, repo);
      await tap(t, 'Tiếp tục đánh giá');
      expect(c.read(assessmentSessionProvider).session!.status, 'ACTIVE');
      expect(c.read(assessmentSessionProvider).retryPending, isFalse);
      expect(find.text('Thử lại yêu cầu'), findsNothing);
      expect(repo.starts, 0);
    });
  }
  for (final status in [408, 499, 503]) {
    testWidgets('uncertain status $status preserves exact retry key/body', (
      t,
    ) async {
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(contract()['active'])
        ..failAnswer = true
        ..answerFailureStatus = status;
      await mount(t, repo);
      await tap(t, 'Phương án thứ hai');
      await tap(t, 'Gửi câu trả lời');
      expect(find.text('Thử lại yêu cầu'), findsOneWidget);
      repo.failAnswer = false;
      await tap(t, 'Thử lại yêu cầu');
      expect(repo.keys.length, 2);
      expect(repo.keys[0], repo.keys[1]);
      expect(repo.options, ['option-y', 'option-y']);
    });
  }
  for (final status in [409, 422, 408, 499, 503]) {
    test('HTTP status $status survives repository normalization', () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final adapter = ApiAdapter(
        (r) => jsonResponse({
          'detail': {'code': 'assessment_not_paused'},
        }, status: status),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://synthetic.example/v1/'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final repo = ApiAssessmentRepository(
        ApiClient(dio, auth, auth.sessionUserId),
      );
      await expectLater(
        repo.transition('session', 'resume', 'key'),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.statusCode, 'status', status)
              .having(
                (e) => e.isDefinitiveRejection,
                'definite',
                status == 409 || status == 422,
              ),
        ),
      );
    });
  }
  for (final terminal in ['COMPLETED', 'CANCELLED']) {
    testWidgets('old goal $terminal exits to current goal without auto start', (
      t,
    ) async {
      final repo = FixtureRepository()
        ..value = ApiAssessmentRepository.parse(contract()['active']);
      final c = await mount(t, repo);
      const nextGoal = CareerGoal(
        id: '00000000-0000-4000-8000-000000000009',
        role: 'Mobile Developer',
        level: 'Fresher',
        technology: 'Flutter',
      );
      await c.read(goalProvider.notifier).save(nextGoal);
      await t.pumpAndSettle();
      expect(find.textContaining('mục tiêu trước'), findsOneWidget);
      if (terminal == 'COMPLETED') {
        await tap(t, 'Phương án thứ nhất');
        await tap(t, 'Gửi câu trả lời');
      } else {
        await tap(t, 'Hủy phiên');
        await tap(t, 'Xác nhận');
      }
      expect(c.read(assessmentSessionProvider).session!.status, terminal);
      final reads = repo.currentReads;
      repo.value = null; // GET current returns no ACTIVE/PAUSED session after completion.
      await tap(t, 'Về phiên hiện tại');
      expect(repo.currentReads, reads + 1);
      expect(repo.starts, 0);
      expect(c.read(assessmentSessionProvider).session, isNull);
      expect(c.read(goalProvider)!.id, nextGoal.id);
      expect(find.text('Mobile Developer'), findsOneWidget);
      expect(find.text('Bắt đầu đánh giá'), findsOneWidget);
      expect(find.text('Về phiên hiện tại'), findsNothing);
    });
  }
}

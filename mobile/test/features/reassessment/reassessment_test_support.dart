import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/features/assessment/data/api_reassessment_repository.dart';
import 'package:iterprep/features/assessment/data/reassessment_journal.dart';
import 'package:iterprep/features/assessment/domain/reassessment.dart';
import 'package:iterprep/features/assessment/reassessment_providers.dart';
import 'package:iterprep/features/assessment/presentation/reassessment_controller.dart';
import 'package:iterprep/features/career/career.dart';

import '../practice/practice_test_support.dart' show PracticeHarness, harness;
import '../learning/learning_test_support.dart';
import '../../support/fake_onboarding_repository.dart';
import '../../support/api_adapter.dart';
export '../learning/learning_test_support.dart' show goal, fixtureId;
export '../../support/api_adapter.dart';

Map<String, dynamic> loopFixture() => jsonDecode(
  File('test/fixtures/reassessment_contract.json').readAsStringSync(),
) as Map<String, dynamic>;
final loopScope = ReassessmentScope(
  goal.id!,
  fixtureId(10),
  fixtureId(22),
  fixtureId(1),
);

class LoopHarness {
  LoopHarness(this.h) {
    h.f['plan'] = f['plan'];
    h.onGet = (r) => get(r);
    h.onPost = (r) => onPost?.call(r) ?? post(r);
  }
  final PracticeHarness h;
  final f = loopFixture();
  final sessions = <String, Map<String, dynamic>>{};
  final entries = <Map<String, dynamic>>[];
  final receipts = <String, ({String body, Object? value, int status})>{};
  String? currentId;
  String readinessCode = 'ready';
  String? comparisonError, completeError;
  int starts = 0, answers = 0, completions = 0, adjustments = 0;
  bool historyVisible = true;
  String jobStatus = 'QUEUED';
  Map<String, dynamic>? adjustedPlan;
  FutureOr<ResponseBody> Function(RequestOptions)? onPost;
  ResponseBody? Function(RequestOptions)? onGet;
  Map<String, dynamic> get plan => h.plan;
  List<RequestOptions> get posts => h.posts;
  ApiReassessmentRepository repository({String user = 'learner-1'}) =>
      ApiReassessmentRepository(
        h.api,
        ReassessmentJournal(h.preferences, user),
      );
  void add({
    String state = 'ACTIVE',
    String mode = 'REASSESS',
    String? baseline,
    bool current = true,
    int id = 70,
  }) {
    final key = fixtureId(id);
    sessions[key] = {
      ...f[state == 'COMPLETED' ? 'completed' : 'active'] as Map,
      'id': key,
      'status': state,
      if (state == 'CANCELLED') 'current_item': null,
    };
    entries.insert(0, {
      'id': key,
      'mode': mode,
      'baseline_id': mode == 'REASSESS'
          ? baseline ?? loopScope.baselineId
          : null,
      'status': state,
      'created_at': '2026-12-15T01:00:00Z',
      'finished_at': state == 'COMPLETED' ? '2026-12-15T02:00:00Z' : null,
      'stop_reason': null,
    });
    if (current && state != 'COMPLETED' && state != 'CANCELLED') {
      currentId = key;
    }
  }

  ResponseBody? get(RequestOptions r) {
    final custom = onGet?.call(r);
    if (custom != null) return custom;
    if (r.path == 'plans/${fixtureId(12)}' && adjustedPlan != null) {
      return jsonResponse(adjustedPlan);
    }
    if (r.path.endsWith('/active-plan') &&
        adjustedPlan?['status'] == 'ACTIVE') {
      return jsonResponse(adjustedPlan);
    }
    if (r.path == 'assessments/current') {
      return jsonResponse(currentId == null ? null : sessions[currentId]);
    }
    if (r.path.endsWith('/assessment-readiness')) {
      return jsonResponse({
        'ready': currentId == null && readinessCode == 'ready',
        'code': currentId == null ? readinessCode : 'assessment_already_open',
        'missing_skills': [],
      });
    }
    if (r.path.endsWith('/assessments')) {
      final cursor = r.queryParameters['cursor'] as String?;
      return jsonResponse(
        historyVisible
            ? entries
                  .where(
                    (e) =>
                        cursor == null ||
                        (e['id'] as String).compareTo(cursor) < 0,
                  )
                  .take(20)
                  .toList()
            : [],
      );
    }
    if (r.path.endsWith('/comparison')) {
      return comparisonError == null
          ? jsonResponse(f['comparison'])
          : failure(comparisonError!);
    }
    if (r.path.startsWith('assessments/')) {
      return jsonResponse(sessions[r.path.split('/')[1]]);
    }
    if (r.path.startsWith('ai/runs/')) {
      return jsonResponse({
        ...learningFixture()['job'] as Map,
        'kind': 'ADJUST',
        'status': jobStatus,
        if (jobStatus != 'SUCCEEDED') 'result': null,
      });
    }
    return null;
  }

  ResponseBody failure(String code, {int status = 409}) => jsonResponse({
    'detail': {'code': code},
  }, status: status);
  ResponseBody post(RequestOptions r) {
    final identity = '${r.path}:${r.headers['Idempotency-Key']}',
        body = jsonEncode(r.data),
        previous = receipts[identity];
    if (previous != null) {
      return previous.body == body
          ? jsonResponse(previous.value, status: previous.status)
          : failure('idempotency_conflict');
    }
    Object? value;
    var status = 200;
    if (r.path == 'assessments') {
      starts++;
      var id = 70;
      while (sessions.containsKey(fixtureId(id))) {
        id++;
      }
      add(id: id);
      currentId = fixtureId(id);
      value = sessions[currentId];
      status = 201;
    } else if (r.path.startsWith('assessments/')) {
      final id = r.path.split('/')[1], action = r.path.split('/').last;
      if (action == 'answers') {
        answers++;
        sessions[id] = {...f['completed'] as Map, 'id': id};
        currentId = null;
      } else if (action == 'cancel') {
        sessions[id] = {
          ...sessions[id]!,
          'status': 'CANCELLED',
          'current_item': null,
        };
        currentId = null;
      } else if (action == 'pause' || action == 'resume') {
        sessions[id] = {
          ...sessions[id]!,
          'status': action == 'pause' ? 'PAUSED' : 'ACTIVE',
        };
      } else if (action == 'finish') {
        sessions[id] = {...f['completed'] as Map, 'id': id};
        currentId = null;
      }
      entries.firstWhere((e) => e['id'] == id)['status'] =
          sessions[id]!['status'];
      value = sessions[id];
    } else if (r.path == 'tasks/${loopScope.taskId}/complete') {
      if (completeError != null) return failure(completeError!);
      completions++;
      plan['tasks'][2]['status'] = 'COMPLETED';
      plan['tasks'][2]['reassessment_id'] = (r.data as Map)['assessment_id'];
      value = plan;
    } else if (r.path.endsWith('/adjustments')) {
      adjustments++;
      value = {
        ...learningFixture()['job'] as Map,
        'kind': 'ADJUST',
        'status': jobStatus,
        if (jobStatus != 'SUCCEEDED') 'result': null,
      };
      status = 202;
    } else if (r.path == 'plans') {
      adjustedPlan = {
        ...plan,
        'id': fixtureId(12),
        'version': 2,
        'parent_plan_id': loopScope.planId,
        'assessment_id': fixtureId(70),
        'ai_run_id': fixtureId(11),
        'status': 'DRAFT',
        'tasks': jsonDecode(jsonEncode(plan['tasks'])),
      };
      for (var i = 0; i < 3; i++) {
        final t = adjustedPlan!['tasks'][i];
        t['id'] = fixtureId(30 + i);
        t['carried_from_id'] = i < 2 ? fixtureId(20 + i) : null;
        if (i == 2) {
          t['status'] = 'PENDING';
          t['reassessment_id'] = null;
        }
      }
      value = adjustedPlan;
      status = 201;
    } else if (r.path == 'plans/${fixtureId(12)}/confirm') {
      plan['status'] = 'SUPERSEDED';
      adjustedPlan!['status'] = 'ACTIVE';
      for (var i = 0; i < 3; i++) {
        final t = adjustedPlan!['tasks'][i];
        t['id'] = fixtureId(30 + i);
        t['carried_from_id'] = i < 2 ? fixtureId(20 + i) : null;
        if (i == 2) {
          t['status'] = 'PENDING';
          t['reassessment_id'] = null;
        }
      }
      value = adjustedPlan;
    } else {
      return h.server(r);
    }
    final frozen = jsonDecode(jsonEncode(value));
    receipts[identity] = (body: body, value: frozen, status: status);
    return jsonResponse(frozen, status: status);
  }

  Future<void> pin({String state = 'ACTIVE'}) async {
    add(state: state);
    await repository().remember(
      loopScope,
      const ReassessmentCheckpoint(),
      ReassessmentCheckpoint(sessionId: fixtureId(70)),
    );
  }
}

Future<LoopHarness> loopHarness() async => LoopHarness(await harness());
Future<ProviderContainer> loopController(LoopHarness h) async {
  final career = LearningCareer()..current = goal;
  final c = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(career),
      reassessmentRepositoryProvider.overrideWithValue(h.repository()),
    ],
  );
  addTearDown(c.dispose);
  c.listen(reassessmentControllerProvider(loopScope), (_, _) {});
  await loopView(c, (v) => !v.loading);
  return c;
}

class LearningCareer extends FakeOnboardingRepository {}

Future<void> loopView(
  ProviderContainer c,
  bool Function(ReassessmentView) predicate,
) async {
  for (var i = 0; i < 100; i++) {
    if (predicate(c.read(reassessmentControllerProvider(loopScope)))) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail(
    'Reassessment state did not settle: ${c.read(reassessmentControllerProvider(loopScope)).error}',
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/learning/data/api_learning_repository.dart';
import 'package:iterprep/features/learning/domain/learning_plan.dart';
import 'package:iterprep/features/learning/domain/learning_repository.dart';

Map<String, dynamic> learningFixture() =>
    jsonDecode(File('test/fixtures/learning_contract.json').readAsStringSync())
        as Map<String, dynamic>;
const goal = CareerGoal(
  id: '00000000-0000-4000-8000-000000000002',
  frameworkId: '00000000-0000-4000-8000-000000000006',
  version: 1,
  role: 'Backend Developer',
  level: 'Fresher',
  technology: 'Python',
  isCurrent: true,
);
String fixtureId(int n) =>
    '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
LearningPlan planFixture({
  String state = 'DRAFT',
  bool usable = true,
  int version = 1,
}) {
  final raw = learningFixture()[state == 'ACTIVE' ? 'active' : 'draft'];
  raw['status'] = state;
  raw['usable'] = usable;
  raw['version'] = version;
  if (!usable) raw['unavailable_reason'] = 'source_withdrawn';
  return ApiLearningRepository.parsePlan(raw);
}

class LearningFake implements LearningRepository {
  LearningReadiness ready = LearningReadiness(
    true,
    'ready',
    assessmentId: fixtureId(1),
  );
  LearningReadiness recovery = LearningReadiness(
    true,
    'replacement_ready',
    assessmentId: fixtureId(1),
  );
  LearningPlan? active, selected;
  LearningJob? job;
  final checkpoints = <String, LearningCheckpoint>{};
  final commands = <LearningMutation>[];
  final writes = <LearningCheckpoint>[];
  final histories = <LearningHistory>[];
  int loads = 0, readyReads = 0, planReads = 0;
  Object? loadError, commandError;
  bool failSave = false, changeEvidence = false;
  Completer<LearningBundle>? loadWait;
  Completer<LearningReceipt>? commandWait;
  Completer<LearningReadiness>? readinessWait;
  final names = {fixtureId(4): 'Python cơ bản', fixtureId(5): 'SQL quan hệ'};
  @override
  Future<LearningCheckpoint> checkpoint(String goalId) async =>
      checkpoints[goalId] ?? const LearningCheckpoint();
  @override
  Future<bool> remember(
    String goalId,
    LearningCheckpoint expected,
    LearningCheckpoint value,
  ) async {
    if (failSave) throw StateError('Synthetic write failure');
    final current = await checkpoint(goalId);
    if (!current.sameAs(expected)) return false;
    checkpoints[goalId] = value.atRevision(current.revision + 1);
    writes.add(value);
    return true;
  }

  @override
  Future<void> dispatch(String goalId, LearningMutation request) async {
    final cp = await checkpoint(goalId);
    if (!request.sameAs(cp.pending) || cp.attempts >= 3) return;
    await remember(
      goalId,
      cp,
      LearningCheckpoint(
        jobId: cp.jobId,
        assessmentId: cp.assessmentId,
        planId: cp.planId,
        pending: request,
        attempts: cp.attempts + 1,
      ),
    );
    LearningReceipt receipt;
    try {
      receipt = await execute(request);
    } on ApiFailure catch (e) {
      if (e.isDefinitiveRejection) {
        final current = await checkpoint(goalId);
        if (request.sameAs(current.pending)) {
          await remember(
            goalId,
            current,
            LearningCheckpoint(
              jobId: current.jobId,
              assessmentId: current.assessmentId,
              planId: current.planId,
            ),
          );
        }
      }
      rethrow;
    }
    final current = await checkpoint(goalId), plan = receipt.plan;
    if (!request.sameAs(current.pending)) return;
    await remember(
      goalId,
      current,
      LearningCheckpoint(
        jobId: receipt.job?.id ?? current.jobId,
        assessmentId: receipt.job != null
            ? request.assessmentId
            : current.assessmentId,
        planId: plan?.id ?? current.planId,
      ),
    );
  }

  @override
  Future<LearningBundle> load(CareerGoal goal, LearningCheckpoint cp) async {
    loads++;
    if (loadError != null) throw loadError!;
    if (loadWait != null) return loadWait!.future;
    return LearningBundle(
      readiness: ready,
      names: names,
      history: List.unmodifiable(histories),
      active: active,
      selected: selected,
      job: job,
      recovery: active != null && !active!.usable ? recovery : null,
    );
  }

  @override
  Future<LearningReadiness> readiness(
    String id, {
    String? recoveryPlanId,
  }) async {
    readyReads++;
    if (readinessWait != null) return readinessWait!.future;
    if (changeEvidence) {
      return LearningReadiness(true, 'ready', assessmentId: fixtureId(99));
    }
    return recoveryPlanId == null ? ready : recovery;
  }

  @override
  Future<LearningPlan> plan(String id) async {
    planReads++;
    return selected ?? planFixture();
  }

  @override
  Future<List<LearningHistory>> history(
    String goalId, {
    String? cursor,
  }) async => [];
  @override
  Future<LearningReceipt> execute(LearningMutation request) async {
    commands.add(request);
    if (commandError != null) throw commandError!;
    if (commandWait != null) return commandWait!.future;
    switch (request.command) {
      case LearningCommand.generate:
      case LearningCommand.replace:
        job = LearningJob(fixtureId(11), 'QUEUED', 'PLAN');
        return LearningReceipt(job: job);
      case LearningCommand.adjust:
        job = LearningJob(fixtureId(11), 'QUEUED', 'ADJUST');
        return LearningReceipt(job: job);
      case LearningCommand.materialize:
        selected = planFixture();
        return LearningReceipt(plan: selected);
      case LearningCommand.confirm:
        active = planFixture(state: 'ACTIVE');
        selected = active;
        return LearningReceipt(plan: active);
      case LearningCommand.reject:
        selected = planFixture(state: 'REJECTED');
        return LearningReceipt(plan: selected);
    }
  }

  void pending({
    LearningCommand command = LearningCommand.generate,
    int attempts = 1,
  }) {
    checkpoints[goal.id!] = LearningCheckpoint(
      pending: LearningMutation(
        command,
        command == LearningCommand.generate ? goal.id! : fixtureId(10),
        fixtureId(40),
        assessmentId: fixtureId(1),
      ),
      attempts: attempts,
    );
  }

  void unavailable() {
    ready = const LearningReadiness(false, 'ai_v2_live_acceptance_required');
  }

  void networkFailure() {
    commandError = const ApiFailure('PRIVATE untrusted body');
  }
}

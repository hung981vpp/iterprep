import '../../../core/network/api_client.dart';
import '../../career/domain/career_goal.dart';
import '../domain/learning_plan.dart';
import '../domain/learning_repository.dart';
import 'learning_journal.dart';

class ApiLearningRepository implements LearningRepository {
  ApiLearningRepository(this.api, this.journal);
  final ApiClient api;
  final LearningJournal journal;
  @override
  Future<LearningCheckpoint> checkpoint(String goalId) => journal.read(goalId);
  @override
  Future<bool> remember(
    String goalId,
    LearningCheckpoint expected,
    LearningCheckpoint value,
  ) => journal.compareAndSet(goalId, expected, value);

  @override
  Future<void> dispatch(String goalId, LearningMutation request) =>
      journal.singleFlight(goalId, request, () async {
        final current = await checkpoint(goalId);
        if (!request.sameAs(current.pending) || current.attempts >= 3) return;
        final reserved = LearningCheckpoint(
          jobId: current.jobId,
          assessmentId: current.assessmentId,
          planId: current.planId,
          pending: request,
          attempts: current.attempts + 1,
        );
        if (!await remember(goalId, current, reserved)) return;
        LearningReceipt receipt;
        try {
          receipt = await execute(request);
        } on ApiFailure catch (e) {
          if (e.isDefinitiveRejection) {
            final latest = await checkpoint(goalId);
            if (request.sameAs(latest.pending) &&
                latest.attempts == reserved.attempts) {
              await remember(
                goalId,
                latest,
                LearningCheckpoint(
                  jobId: latest.jobId,
                  assessmentId: latest.assessmentId,
                  planId: latest.planId,
                ),
              );
            }
          }
          rethrow;
        }
        final latest = await checkpoint(goalId);
        if (!request.sameAs(latest.pending)) return;
        final plan = receipt.plan;
        if (plan != null &&
            (plan.goalId != goalId ||
                (request.command == LearningCommand.materialize &&
                    plan.assessmentId != latest.assessmentId))) {
          throw const FormatException('Plan scope mismatch');
        }
        await remember(
          goalId,
          latest,
          LearningCheckpoint(
            jobId: receipt.job?.id ?? latest.jobId,
            assessmentId: receipt.job != null
                ? request.assessmentId
                : latest.assessmentId,
            planId: plan?.id ?? latest.planId,
          ),
        );
      });
  @override
  Future<LearningReadiness> readiness(
    String goalId, {
    String? recoveryPlanId,
  }) async {
    dynamic raw;
    try {
      raw = await api.request(
        recoveryPlanId == null
            ? 'goals/$goalId/learning-readiness'
            : 'plans/$recoveryPlanId/recovery-readiness',
      ) as Map;
    } on ApiFailure catch (e) {
      if (e.statusCode == 503 ||
          (e.statusCode == 409 &&
              e.code != null &&
              !{'goal_not_current', 'goal_not_found'}.contains(e.code))) {
        return LearningReadiness(false, e.code ?? 'learning_unavailable');
      }
      rethrow;
    }
    final r = raw as Map;
    final result = LearningReadiness(
      r['ready'] as bool,
      r['code'] as String,
      assessmentId: r['assessment_id'] as String?,
    );
    if (result.ready && result.assessmentId == null) {
      throw const FormatException('Missing evidence identity');
    }
    return result;
  }

  @override
  Future<LearningBundle> load(
    CareerGoal goal,
    LearningCheckpoint checkpoint,
  ) async {
    if (goal.id == null ||
        goal.frameworkId == null ||
        goal.version == null ||
        !goal.isCurrent) {
      throw const ApiFailure(
        'Hãy cập nhật mục tiêu hiện tại.',
        code: 'goal_not_current',
      );
    }
    final framework =
        await api.request('catalog/frameworks/${goal.frameworkId}') as Map;
    if (framework['id'] != goal.frameworkId ||
        framework['version'] != goal.version) {
      throw const ApiFailure(
        'Khung năng lực đã thay đổi.',
        code: 'goal_not_current',
      );
    }
    final names = <String, String>{};
    for (final row in framework['skills'] as List) {
      final s = row as Map;
      final id = s['id'] as String;
      if (names.containsKey(id)) throw const FormatException('Duplicate skill');
      names[id] = s['name'] as String;
    }
    final ready = await readiness(goal.id!);
    final raw = await api.request('goals/${goal.id}/active-plan');
    final active = raw == null ? null : parsePlan(raw);
    if (active != null && active.status != 'ACTIVE') {
      throw const FormatException('Invalid active plan');
    }
    final selected = checkpoint.planId == null
        ? null
        : active?.id == checkpoint.planId
        ? active
        : await plan(checkpoint.planId!);
    for (final p in [active, selected]) {
      if (p != null &&
          (p.goalId != goal.id ||
              p.tasks.any((t) => !names.containsKey(t.skillId)))) {
        throw const ApiFailure(
          'Lộ trình thuộc phạm vi khác.',
          code: 'plan_scope_changed',
        );
      }
    }
    final rows = await history(goal.id!);
    LearningJob? job;
    if (checkpoint.jobId != null) {
      job = parseJob(await api.request('ai/runs/${checkpoint.jobId}'));
      if (job.id != checkpoint.jobId) {
        throw const FormatException('Job identity mismatch');
      }
    }
    final recovery = active != null && !active.usable
        ? await readiness(goal.id!, recoveryPlanId: active.id)
        : null;
    return LearningBundle(
      readiness: ready,
      names: Map.unmodifiable(names),
      history: rows,
      active: active,
      selected: selected,
      job: job,
      recovery: recovery,
    );
  }

  @override
  Future<LearningPlan> plan(String id) async {
    final p = parsePlan(await api.request('plans/$id'));
    if (p.id != id) throw const FormatException('Plan identity mismatch');
    return p;
  }

  @override
  Future<List<LearningHistory>> history(String goalId, {String? cursor}) async {
    final raw = await api.request(
      'goals/$goalId/plans',
      query: {'limit': 20, 'cursor': ?cursor},
    ) as List;
    return List.unmodifiable(
      raw.map(
        (r) => LearningHistory(
          r['id'] as String,
          r['version'] as int,
          r['status'] as String,
          r['based_on_assessment_id'] as String,
        ),
      ),
    );
  }

  @override
  Future<LearningReceipt> execute(LearningMutation request) async {
    final id = request.target;
    final (path, body) = switch (request.command) {
      LearningCommand.generate => (
        'goals/$id/learning-plan-jobs',
        <String, dynamic>{'assessment_id': request.assessmentId},
      ),
      LearningCommand.replace => (
        'plans/$id/replacements',
        <String, dynamic>{'assessment_id': request.assessmentId},
      ),
      LearningCommand.adjust => (
        'plans/$id/adjustments',
        <String, dynamic>{'assessment_id': request.assessmentId},
      ),
      LearningCommand.materialize => (
        'plans',
        <String, dynamic>{'ai_run_id': id},
      ),
      LearningCommand.confirm => ('plans/$id/confirm', <String, dynamic>{}),
      LearningCommand.reject => ('plans/$id/reject', <String, dynamic>{}),
    };
    final raw = await api.request(
      path,
      method: 'POST',
      data: body,
      idempotencyKey: request.key,
    );
    if (request.command == LearningCommand.generate ||
        request.command == LearningCommand.replace ||
        request.command == LearningCommand.adjust) {
      final job = parseJob(raw);
      if (job.kind !=
          (request.command == LearningCommand.adjust ? 'ADJUST' : 'PLAN')) {
        throw const FormatException('Job kind mismatch');
      }
      return LearningReceipt(job: job);
    }
    final p = parsePlan(raw);
    if (request.command == LearningCommand.materialize
        ? p.runId != id
        : p.id != id) {
      throw const FormatException('Receipt identity mismatch');
    }
    return LearningReceipt(plan: p);
  }

  static LearningJob parseJob(dynamic raw) {
    final r = raw as Map;
    final status = r['status'] as String, kind = r['kind'] as String;
    if (!{
          'QUEUED',
          'RUNNING',
          'SUCCEEDED',
          'FALLBACK',
          'FAILED',
        }.contains(status) ||
        !{'PLAN', 'ADJUST'}.contains(kind)) {
      throw const FormatException('Unsupported job');
    }
    return LearningJob(
      r['id'] as String,
      status,
      kind,
      errorCode: r['error_code'] as String?,
      resultType: (r['result'] as Map?)?['type'] as String?,
    );
  }

  static LearningPlan parsePlan(dynamic raw) {
    final r = raw as Map;
    if (!{
          'DRAFT',
          'ACTIVE',
          'COMPLETED',
          'SUPERSEDED',
          'REJECTED',
        }.contains(r['status']) ||
        r['version'] is! int ||
        (r['version'] as int) < 1) {
      throw const FormatException('Invalid plan');
    }
    final tasks = <LearningTask>[], ids = <String>{};
    for (final raw in r['tasks'] as List) {
      final t = raw as Map, p = t['progress'] as Map, id = t['id'] as String;
      if (!{'STUDY', 'PRACTICE', 'REASSESS'}.contains(t['task_type']) ||
          !{
            'PENDING',
            'IN_PROGRESS',
            'COMPLETED',
            'SKIPPED',
          }.contains(t['status'])) {
        throw const FormatException('Invalid task');
      }
      if (!ids.add(id)) throw const FormatException('Duplicate task');
      final answered = p['answered'] as int,
          qualifying = p['qualifying_answers'] as int,
          correct = p['correct'] as int;
      if (answered < 0 ||
          qualifying < 0 ||
          correct < 0 ||
          qualifying > answered ||
          correct > answered) {
        throw const FormatException('Invalid progress');
      }
      final criteria = t['practice_criteria'] as Map?;
      LearningPracticeCriteria? practice;
      if (criteria != null) {
        final minimum = criteria['min_answers'] as int,
            ratio = (criteria['min_accuracy'] as num).toDouble();
        if (minimum < 1 || !ratio.isFinite || ratio < 0 || ratio > 1) {
          throw const FormatException('Invalid practice criteria');
        }
        practice = LearningPracticeCriteria(
          minimum,
          ratio,
          criteria['require_unassisted'] as bool,
        );
      }
      tasks.add(
        LearningTask(
          practiceCriteria: practice,
          reassessmentId: t['reassessment_id'] as String?,
          carriedFromId: t['carried_from_id'] as String?,
          id: id,
          skillId: t['skill_id'] as String,
          type: t['task_type'] as String,
          title: t['title'] as String,
          content: t['content'] as String,
          reason: t['reason'] as String,
          criteria: t['completion_criteria'] as String,
          status: t['status'] as String,
          answered: answered,
          qualifying: qualifying,
          correct: correct,
          sources: List.unmodifiable(
            (t['sources'] as List).map(
              (s) => LearningSource(
                s['chunk_id'] as String,
                s['source_version_id'] as String,
                s['text_hash'] as String,
                s['locator'] as String,
              ),
            ),
          ),
        ),
      );
    }
    return LearningPlan(
      id: r['id'] as String,
      goalId: r['goal_id'] as String,
      assessmentId: r['assessment_id'] as String,
      version: r['version'] as int,
      status: r['status'] as String,
      summary: r['summary'] as String,
      usable: r['usable'] as bool,
      parentId: r['parent_plan_id'] as String?,
      runId: r['ai_run_id'] as String?,
      unavailableReason: r['unavailable_reason'] as String?,
      tasks: List.unmodifiable(tasks),
    );
  }
}

import '../../../core/network/api_client.dart';
import '../../career/domain/career_goal.dart';
import '../../learning/data/api_learning_repository.dart';
import '../domain/reassessment.dart';
import 'api_assessment_repository.dart';
import 'reassessment_journal.dart';
import 'session_ownership.dart';

class ApiReassessmentRepository implements ReassessmentRepository {
  ApiReassessmentRepository(this.api, this.journal);
  final ApiClient api;
  final ReassessmentJournal journal;
  @override
  Future<ReassessmentCheckpoint> checkpoint(ReassessmentScope scope) =>
      journal.read(scope);
  @override
  Future<bool> remember(
    ReassessmentScope scope,
    ReassessmentCheckpoint expected,
    ReassessmentCheckpoint next,
  ) => journal.compareAndSet(scope, expected, next);
  @override
  Future<List<AssessmentHistoryEntry>> history(
    String goalId, {
    String? cursor,
  }) async {
    final raw = await api.request(
      'goals/$goalId/assessments',
      query: {'limit': 20, 'cursor': ?cursor},
    ) as List;
    final ids = <String>{};
    return List.unmodifiable(
      raw.map((r) {
        final mode = r['mode'] as String,
            baseline = r['baseline_id'] as String?,
            status = r['status'] as String,
            id = r['id'] as String;
        if (!ids.add(id) ||
            !{'INITIAL', 'REASSESS'}.contains(mode) ||
            !{'ACTIVE', 'PAUSED', 'COMPLETED', 'CANCELLED'}.contains(status) ||
            (mode == 'REASSESS') != (baseline != null)) {
          throw const FormatException('History identity');
        }
        return AssessmentHistoryEntry(
          id,
          mode,
          baseline,
          status,
          DateTime.parse(r['created_at'] as String),
          r['finished_at'] == null
              ? null
              : DateTime.parse(r['finished_at'] as String),
        );
      }),
    );
  }

  Future<AssessmentHistoryEntry> _identity(String goalId, String id) async {
    String? cursor;
    final seen = <String>{};
    // shortcut: at most 1,000 rows per lookup; unavailable identity fails closed.
    for (var page = 0; page < 50; page++) {
      final rows = await history(goalId, cursor: cursor);
      for (final row in rows) {
        if (!seen.add(row.id)) {
          throw const FormatException('Repeated history page');
        }
        if (row.id == id) return row;
      }
      if (rows.length < 20) break;
      cursor = rows.last.id;
    }
    throw const ApiFailure(
      'Identity unavailable',
      code: 'assessment_identity_unavailable',
      statusCode: 409,
    );
  }

  @override
  Future<AssessmentRecord> record(String goalId, String id) async {
    final identity = await _identity(goalId, id);
    final session = ApiAssessmentRepository.parse(
      await api.request('assessments/$id'),
    );
    if (session.id != id || session.goalId != goalId) {
      throw const FormatException('Session identity');
    }
    AssessmentComparison? comparison;
    String? code;
    if (identity.mode == 'REASSESS' &&
        session.status == 'COMPLETED' &&
        !session.resultAvailable) {
      code = 'comparison_evidence_unavailable';
    }
    if (identity.mode == 'REASSESS' &&
        session.status == 'COMPLETED' &&
        session.resultAvailable &&
        session.measurementMode == 'CALIBRATED') {
      try {
        comparison = parseComparison(
          await api.request('assessments/$id/comparison'),
        );
        if (comparison.assessmentId != id ||
            comparison.baselineId != identity.baselineId) {
          throw const FormatException('Comparison identity');
        }
      } on ApiFailure catch (e) {
        if (!{404, 409, 503}.contains(e.statusCode)) rethrow;
        code = e.code ?? 'comparison_evidence_unavailable';
      }
    }
    return AssessmentRecord(session, identity, comparison, code);
  }

  @override
  Future<ReassessmentBundle> load(
    CareerGoal goal,
    ReassessmentScope scope,
    ReassessmentCheckpoint cp,
  ) async {
    if (!goal.isCurrent ||
        goal.id != scope.goalId ||
        goal.frameworkId == null ||
        goal.version == null) {
      throw const ApiFailure(
        'Goal changed',
        code: 'goal_not_current',
        statusCode: 409,
      );
    }
    final framework =
        await api.request('catalog/frameworks/${goal.frameworkId}') as Map;
    if (framework['id'] != goal.frameworkId ||
        framework['version'] != goal.version) {
      throw const FormatException('Framework changed');
    }
    final names = <String, String>{
      for (final s in framework['skills'] as List)
        s['id'] as String: s['name'] as String,
    };
    final plan = ApiLearningRepository.parsePlan(
      await api.request('plans/${scope.planId}'),
    );
    final index = plan.tasks.indexWhere((t) => t.id == scope.taskId);
    if (plan.id != scope.planId ||
        plan.goalId != scope.goalId ||
        plan.assessmentId != scope.baselineId ||
        index < 0 ||
        plan.tasks[index].type != 'REASSESS' ||
        plan.tasks.any((t) => !names.containsKey(t.skillId))) {
      throw const FormatException('Reassessment plan scope');
    }
    final active =
        await api.request('goals/${scope.goalId}/active-plan') as Map?;
    final exactActive = active?['id'] == scope.planId;
    final prerequisites = plan.tasks
        .take(index)
        .every((t) => t.status == 'COMPLETED');
    final rawCurrent = await api.request('assessments/current');
    final current = rawCurrent == null
        ? null
        : ApiAssessmentRepository.parse(rawCurrent);
    AssessmentRecord? selected;
    var foreign = false;
    if (current != null && !current.terminal) {
      if (current.goalId != scope.goalId) {
        foreign = true;
      } else {
        final identity = await _identity(scope.goalId, current.id);
        foreign =
            identity.mode != 'REASSESS' ||
            identity.baselineId != scope.baselineId;
      }
    }
    final id =
        cp.sessionId ??
        plan.tasks[index].reassessmentId ??
        (!foreign ? current?.id : null);
    if (id != null) {
      selected = await record(scope.goalId, id);
      if (selected.identity.mode != 'REASSESS' ||
          selected.identity.baselineId != scope.baselineId) {
        throw const ApiFailure(
          'Session scope mismatch',
          code: 'reassessment_identity_mismatch',
          statusCode: 409,
        );
      }
      if (current != null && !current.terminal && current.id != id) {
        foreign = true;
      }
    }
    final r = await api.request(
      'goals/${scope.goalId}/assessment-readiness',
      query: {'mode': 'REASSESS', 'baseline_id': scope.baselineId},
    ) as Map;
    if (selected?.comparison != null &&
        selected!.comparison!.skills.any(
          (s) => !names.containsKey(s.skillId),
        )) {
      throw const FormatException('Comparison skill scope');
    }
    return ReassessmentBundle(
      plan,
      plan.tasks[index],
      Map.unmodifiable(names),
      prerequisites && exactActive,
      r['ready'] as bool,
      r['code'] as String,
      selected,
      foreign,
      await history(scope.goalId),
    );
  }

  @override
  Future<void> dispatch(
    ReassessmentScope scope,
    ReassessmentMutation request,
  ) => journal.singleFlight(scope, request, () async {
    ReassessmentJournal.validate(scope, request);
    final old = await checkpoint(scope);
    if (old.sessionId != null) {
      await SessionOwnership(
        journal.preferences,
        journal.userId,
      ).claim(old.sessionId!, scope.key);
    }
    if (!request.sameAs(old.pending) || old.attempts >= 3) return;
    if (request.action != ReassessmentAction.start && old.sessionId == null) {
      throw const FormatException('Missing session pin');
    }
    if (!{
          ReassessmentAction.start,
          ReassessmentAction.complete,
        }.contains(request.action) &&
        request.target != old.sessionId) {
      throw const FormatException('Wrong session target');
    }
    if (!await remember(
      scope,
      old,
      ReassessmentCheckpoint(
        sessionId: old.sessionId,
        pending: request,
        attempts: old.attempts + 1,
      ),
    )) {
      return;
    }
    if (request.action == ReassessmentAction.complete &&
        request.assessmentId != old.sessionId) {
      throw const FormatException('Completion pin mismatch');
    }
    String? receiptId;
    var acknowledged = false;
    try {
      final a = request.action;
      final (path, body) = switch (a) {
        ReassessmentAction.start => (
          'assessments',
          <String, dynamic>{
            'goal_id': scope.goalId,
            'mode': 'REASSESS',
            'baseline_id': scope.baselineId,
          },
        ),
        ReassessmentAction.answer => (
          'assessments/${request.target}/answers',
          <String, dynamic>{
            'item_id': request.itemId,
            'option_id': request.optionId,
          },
        ),
        ReassessmentAction.complete => (
          'tasks/${scope.taskId}/complete',
          <String, dynamic>{'assessment_id': request.assessmentId},
        ),
        _ => ('assessments/${request.target}/${a.name}', null),
      };
      final raw = await api.request(
        path,
        method: 'POST',
        data: body,
        idempotencyKey: request.key,
      );
      acknowledged = true;
      if (a == ReassessmentAction.complete) {
        final plan = ApiLearningRepository.parsePlan(raw);
        if (plan.id != scope.planId ||
            plan.goalId != scope.goalId ||
            plan.assessmentId != scope.baselineId ||
            !plan.tasks.any(
              (t) =>
                  t.id == scope.taskId &&
                  t.type == 'REASSESS' &&
                  t.status == 'COMPLETED' &&
                  t.reassessmentId == old.sessionId,
            )) {
          throw const FormatException('Milestone receipt identity');
        }
      } else {
        final session = ApiAssessmentRepository.parse(raw);
        if (session.goalId != scope.goalId ||
            (a != ReassessmentAction.start && session.id != old.sessionId)) {
          throw const FormatException('Session receipt identity');
        }
        final identity = await _identity(scope.goalId, session.id);
        if (identity.mode != 'REASSESS' ||
            identity.baselineId != scope.baselineId) {
          throw const FormatException('Reassessment receipt mode/baseline');
        }
        await SessionOwnership(
          journal.preferences,
          journal.userId,
        ).claim(session.id, scope.key);
        receiptId = session.id;
      }
    } on ApiFailure catch (e) {
      if (!acknowledged && e.isDefinitiveRejection) {
        final latest = await checkpoint(scope);
        if (request.sameAs(latest.pending) &&
            latest.attempts == old.attempts + 1) {
          await remember(
            scope,
            latest,
            ReassessmentCheckpoint(sessionId: latest.sessionId),
          );
        }
      }
      rethrow;
    }
    final latest = await checkpoint(scope);
    if (request.sameAs(latest.pending)) {
      await remember(
        scope,
        latest,
        ReassessmentCheckpoint(sessionId: receiptId ?? latest.sessionId),
      );
    }
  });
  static AssessmentComparison parseComparison(dynamic raw) {
    final r = raw as Map;
    if (r['comparable'] != true ||
        r['statistical_significance_claimed'] != false) {
      throw const FormatException('Unsafe comparison');
    }
    double number(dynamic value) {
      final n = (value as num).toDouble();
      if (!n.isFinite) throw const FormatException('Nonfinite comparison');
      return n;
    }

    final ids = <String>{};
    final rows = (r['skills'] as List).map((s) {
      final id = s['skill_id'] as String,
          before = s['status_before'] as String,
          after = s['status_after'] as String;
      final sdB = number(s['sd_before']),
          sdA = number(s['sd_after']),
          gap = number(s['remaining_gap']);
      final eB = s['evidence_before'] as int, eA = s['evidence_after'] as int;
      if (!ids.add(id) ||
          !{'MET', 'BELOW'}.contains(before) ||
          !{'MET', 'BELOW'}.contains(after) ||
          sdB < 0 ||
          sdA < 0 ||
          gap < 0 ||
          eB <= 0 ||
          eA <= 0) {
        throw const FormatException('Invalid comparison evidence');
      }
      return ComparisonSkill(
        id,
        number(s['theta_before']),
        number(s['theta_after']),
        sdB,
        sdA,
        number(s['delta_theta']),
        number(s['target_theta']),
        gap,
        before,
        after,
        eB,
        eA,
      );
    }).toList();
    if (rows.isEmpty) throw const FormatException('Empty comparison');
    return AssessmentComparison(
      r['baseline_id'] as String,
      r['assessment_id'] as String,
      r['scale_key'] as String,
      List.unmodifiable(rows),
    );
  }
}

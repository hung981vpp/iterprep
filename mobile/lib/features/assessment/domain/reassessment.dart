import '../../career/domain/career_goal.dart';
import '../../learning/domain/learning_plan.dart';
import 'assessment_session.dart';

class ReassessmentScope {
  const ReassessmentScope(
    this.goalId,
    this.planId,
    this.taskId,
    this.baselineId,
  );
  final String goalId, planId, taskId, baselineId;
  String get key => '$goalId.$planId.$taskId.$baselineId';
  @override
  bool operator ==(Object other) =>
      other is ReassessmentScope && key == other.key;
  @override
  int get hashCode => key.hashCode;
}

class AssessmentHistoryEntry {
  const AssessmentHistoryEntry(
    this.id,
    this.mode,
    this.baselineId,
    this.status,
    this.createdAt,
    this.finishedAt,
  );
  final String id, mode, status;
  final String? baselineId;
  final DateTime createdAt;
  final DateTime? finishedAt;
}

class ComparisonSkill {
  const ComparisonSkill(
    this.skillId,
    this.before,
    this.after,
    this.sdBefore,
    this.sdAfter,
    this.delta,
    this.target,
    this.gap,
    this.statusBefore,
    this.statusAfter,
    this.evidenceBefore,
    this.evidenceAfter,
  );
  final String skillId, statusBefore, statusAfter;
  final double before, after, sdBefore, sdAfter, delta, target, gap;
  final int evidenceBefore, evidenceAfter;
}

class AssessmentComparison {
  const AssessmentComparison(
    this.baselineId,
    this.assessmentId,
    this.scale,
    this.skills,
  );
  final String baselineId, assessmentId, scale;
  final List<ComparisonSkill> skills;
}

class AssessmentRecord {
  const AssessmentRecord(
    this.session,
    this.identity,
    this.comparison,
    this.comparisonCode,
  );
  final AssessmentSession session;
  final AssessmentHistoryEntry identity;
  final AssessmentComparison? comparison;
  final String? comparisonCode;
}

enum ReassessmentAction {
  start,
  answer,
  pause,
  resume,
  cancel,
  next,
  finish,
  complete,
}

class ReassessmentMutation {
  const ReassessmentMutation(
    this.action,
    this.target,
    this.key, {
    this.itemId,
    this.optionId,
    this.assessmentId,
  });
  final ReassessmentAction action;
  final String target, key;
  final String? itemId, optionId, assessmentId;
  bool sameAs(ReassessmentMutation? other) =>
      other != null &&
      action == other.action &&
      target == other.target &&
      key == other.key &&
      itemId == other.itemId &&
      optionId == other.optionId &&
      assessmentId == other.assessmentId;
}

class ReassessmentCheckpoint {
  const ReassessmentCheckpoint({
    this.sessionId,
    this.pending,
    this.attempts = 0,
    this.revision = 0,
  });
  final String? sessionId;
  final ReassessmentMutation? pending;
  final int attempts, revision;
  bool sameAs(ReassessmentCheckpoint other) =>
      sessionId == other.sessionId &&
      attempts == other.attempts &&
      revision == other.revision &&
      (pending == null
          ? other.pending == null
          : pending!.sameAs(other.pending));
}

class ReassessmentBundle {
  const ReassessmentBundle(
    this.plan,
    this.task,
    this.names,
    this.prerequisitesMet,
    this.ready,
    this.readinessCode,
    this.record,
    this.foreignSession,
    this.history,
  );
  final LearningPlan plan;
  final LearningTask task;
  final Map<String, String> names;
  final bool prerequisitesMet, ready, foreignSession;
  final String readinessCode;
  final AssessmentRecord? record;
  final List<AssessmentHistoryEntry> history;
  bool get taskUsable =>
      plan.status == 'ACTIVE' &&
      plan.usable &&
      prerequisitesMet &&
      task.status != 'COMPLETED';
}

abstract interface class ReassessmentRepository {
  Future<ReassessmentCheckpoint> checkpoint(ReassessmentScope scope);
  Future<bool> remember(
    ReassessmentScope scope,
    ReassessmentCheckpoint expected,
    ReassessmentCheckpoint next,
  );
  Future<ReassessmentBundle> load(
    CareerGoal goal,
    ReassessmentScope scope,
    ReassessmentCheckpoint checkpoint,
  );
  Future<void> dispatch(ReassessmentScope scope, ReassessmentMutation request);
  Future<List<AssessmentHistoryEntry>> history(String goalId, {String? cursor});
  Future<AssessmentRecord> record(String goalId, String id);
}

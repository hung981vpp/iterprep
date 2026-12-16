enum LearningCommand { generate, replace, adjust, materialize, confirm, reject }

class LearningMutation {
  const LearningMutation(
    this.command,
    this.target,
    this.key, {
    this.assessmentId,
  });
  final LearningCommand command;
  final String target, key;
  final String? assessmentId;
  bool sameAs(LearningMutation? other) =>
      other != null &&
      command == other.command &&
      target == other.target &&
      key == other.key &&
      assessmentId == other.assessmentId;
}

class LearningCheckpoint {
  const LearningCheckpoint({
    this.jobId,
    this.assessmentId,
    this.planId,
    this.pending,
    this.attempts = 0,
    this.revision = 0,
  });
  final String? jobId, assessmentId, planId;
  final LearningMutation? pending;
  final int attempts, revision;
  bool sameAs(LearningCheckpoint other) =>
      revision == other.revision &&
      jobId == other.jobId &&
      assessmentId == other.assessmentId &&
      planId == other.planId &&
      attempts == other.attempts &&
      (pending == null
          ? other.pending == null
          : pending!.sameAs(other.pending));
  LearningCheckpoint atRevision(int value) => LearningCheckpoint(
    jobId: jobId,
    assessmentId: assessmentId,
    planId: planId,
    pending: pending,
    attempts: attempts,
    revision: value,
  );
}

class LearningReadiness {
  const LearningReadiness(this.ready, this.code, {this.assessmentId});
  final bool ready;
  final String code;
  final String? assessmentId;
}

class LearningJob {
  const LearningJob(
    this.id,
    this.status,
    this.kind, {
    this.errorCode,
    this.resultType,
  });
  final String id, status, kind;
  final String? errorCode, resultType;
  bool get running => status == 'QUEUED' || status == 'RUNNING';
  bool get hasDraft =>
      status == 'SUCCEEDED' && errorCode == null && resultType == 'PLAN_DRAFT';
}

class LearningSource {
  const LearningSource(this.chunkId, this.versionId, this.hash, this.locator);
  final String chunkId, versionId, hash, locator;
}

class LearningPracticeCriteria {
  const LearningPracticeCriteria(
    this.minAnswers,
    this.minAccuracy,
    this.unassisted,
  );
  final int minAnswers;
  final double minAccuracy;
  final bool unassisted;
}

class LearningTask {
  const LearningTask({
    required this.id,
    required this.skillId,
    required this.type,
    required this.title,
    required this.content,
    required this.reason,
    required this.criteria,
    required this.status,
    required this.answered,
    required this.qualifying,
    required this.correct,
    required this.sources,
    this.practiceCriteria,
    this.reassessmentId,
    this.carriedFromId,
  });
  final String id, skillId, type, title, content, reason, criteria, status;
  final int answered, qualifying, correct;
  final List<LearningSource> sources;
  final LearningPracticeCriteria? practiceCriteria;
  final String? reassessmentId, carriedFromId;
}

class LearningPlan {
  const LearningPlan({
    required this.id,
    required this.goalId,
    required this.assessmentId,
    required this.version,
    required this.status,
    required this.summary,
    required this.usable,
    required this.tasks,
    this.parentId,
    this.runId,
    this.unavailableReason,
  });
  final String id, goalId, assessmentId, status, summary;
  final String? parentId, runId, unavailableReason;
  final int version;
  final bool usable;
  final List<LearningTask> tasks;
}

class LearningHistory {
  const LearningHistory(this.id, this.version, this.status, this.assessmentId);
  final String id, status, assessmentId;
  final int version;
}

class LearningBundle {
  const LearningBundle({
    required this.readiness,
    required this.names,
    required this.history,
    this.active,
    this.selected,
    this.job,
    this.recovery,
  });
  final LearningReadiness readiness;
  final LearningReadiness? recovery;
  final Map<String, String> names;
  final List<LearningHistory> history;
  final LearningPlan? active, selected;
  final LearningJob? job;
}

class LearningReceipt {
  const LearningReceipt({this.job, this.plan});
  final LearningJob? job;
  final LearningPlan? plan;
}

/// The server's completed milestone pin, never inferred from comparison or practice.
String? adjustmentEvidence(LearningPlan? plan) {
  if (plan == null || plan.status != 'ACTIVE' || !plan.usable) return null;
  final milestones = plan.tasks.where((t) => t.type == 'REASSESS').toList();
  if (milestones.length != 1 || milestones.single.status != 'COMPLETED') {
    return null;
  }
  return milestones.single.reassessmentId;
}

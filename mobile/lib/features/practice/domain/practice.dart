import '../../learning/domain/learning_plan.dart';

class PracticeScope {
  const PracticeScope(this.goalId, this.planId, this.taskId);
  final String goalId, planId, taskId;
  String get key => '$goalId.$planId.$taskId';
  @override
  bool operator ==(Object other) => other is PracticeScope && key == other.key;
  @override
  int get hashCode => key.hashCode;
}

enum PracticeCommand { generate, issue, answer, hint, report, complete }

enum PracticeDifficulty { introductory, standard, challenging }

const practiceReports = [
  'Đáp án hoặc lời giải có vấn đề',
  'Nội dung hoặc phương án chưa rõ',
  'Nguồn tham khảo có vấn đề',
];

class PracticeMutation {
  const PracticeMutation(this.command, this.target, this.key, {this.argument});
  final PracticeCommand command;
  final String target, key;
  final String? argument;
  bool sameAs(PracticeMutation? other) =>
      other != null &&
      command == other.command &&
      target == other.target &&
      key == other.key &&
      argument == other.argument;
}

class PracticeCheckpoint {
  const PracticeCheckpoint({
    this.itemId,
    this.jobId,
    this.reportId,
    this.reportItemId,
    this.pending,
    this.attempts = 0,
    this.revision = 0,
  });
  final String? itemId, jobId, reportId, reportItemId;
  final PracticeMutation? pending;
  final int attempts, revision;
  bool sameAs(PracticeCheckpoint other) =>
      revision == other.revision &&
      itemId == other.itemId &&
      jobId == other.jobId &&
      reportId == other.reportId &&
      reportItemId == other.reportItemId &&
      attempts == other.attempts &&
      (pending == null
          ? other.pending == null
          : pending!.sameAs(other.pending));
  PracticeCheckpoint atRevision(int revision) => PracticeCheckpoint(
    itemId: itemId,
    jobId: jobId,
    reportId: reportId,
    reportItemId: reportItemId,
    pending: pending,
    attempts: attempts,
    revision: revision,
  );
}

class PracticeReadiness {
  const PracticeReadiness(this.ready, this.code);
  final bool ready;
  final String code;
}

class PracticeChoice {
  const PracticeChoice(this.id, this.text);
  final String id, text;
}

class PracticeQuestion {
  const PracticeQuestion(this.stem, this.skillId, this.choices, {this.code});
  final String stem, skillId;
  final String? code;
  final List<PracticeChoice> choices;
}

class PracticeFeedback {
  const PracticeFeedback({
    required this.selected,
    required this.correctOption,
    required this.correct,
    required this.explanation,
    required this.sources,
    required this.answered,
    required this.qualifying,
    required this.correctCount,
  });
  final String selected, correctOption, explanation;
  final bool correct;
  final List<LearningSource> sources;
  final int answered, qualifying, correctCount;
}

class PracticeItem {
  const PracticeItem({
    required this.id,
    required this.goalId,
    required this.taskId,
    required this.status,
    required this.current,
    required this.hintCount,
    this.question,
    this.feedback,
    this.expiresAt,
    this.reason,
  });
  final String id, goalId, taskId, status;
  final bool current;
  final int hintCount;
  final String? reason;
  final DateTime? expiresAt;
  final PracticeQuestion? question;
  final PracticeFeedback? feedback;
  bool expired(DateTime now) => expiresAt != null && !now.isBefore(expiresAt!);
  bool canAnswer(DateTime now) =>
      status == 'ISSUED' && current && question != null && !expired(now);
}

class PracticeGeneration {
  const PracticeGeneration(
    this.id,
    this.status,
    this.ready,
    this.reason, {
    this.review,
    this.validation,
  });
  final String id, status, reason;
  final bool ready;
  final String? review, validation;
  bool get running => status == 'QUEUED' || status == 'RUNNING';
}

class PracticeHistory {
  const PracticeHistory(
    this.id,
    this.taskId,
    this.status,
    this.hintCount,
    this.issuedAt, {
    this.correct,
  });
  final String id, taskId, status;
  final int hintCount;
  final DateTime issuedAt;
  final bool? correct;
}

class PracticeHint {
  const PracticeHint(this.itemId, this.count, this.text, this.source);
  final String itemId, text;
  final int count;
  final LearningSource source;
}

class PracticeReceipt {
  const PracticeReceipt({
    this.item,
    this.jobId,
    this.hint,
    this.reportId,
    this.plan,
  });
  final PracticeItem? item;
  final String? jobId, reportId;
  final PracticeHint? hint;
  final LearningPlan? plan;
}

class PracticeBundle {
  const PracticeBundle({
    required this.plan,
    required this.task,
    required this.skillName,
    required this.prerequisitesMet,
    required this.readiness,
    required this.history,
    this.item,
    this.generation,
  });
  final LearningPlan plan;
  final LearningTask task;
  final String skillName;
  final bool prerequisitesMet;
  final PracticeReadiness readiness;
  final List<PracticeHistory> history;
  final PracticeItem? item;
  final PracticeGeneration? generation;
  bool get taskUsable =>
      plan.status == 'ACTIVE' &&
      plan.usable &&
      prerequisitesMet &&
      task.status != 'COMPLETED';
}

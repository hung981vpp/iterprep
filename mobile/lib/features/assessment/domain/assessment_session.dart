class AssessmentChoice {
  const AssessmentChoice(this.id, this.text);
  final String id, text;
}

class AssessmentQuestion {
  const AssessmentQuestion({
    required this.itemId,
    required this.number,
    required this.stem,
    required this.options,
    required this.expiresAt,
    this.codeSnippet,
  });
  final String itemId, stem;
  final int number;
  final String? codeSnippet;
  final List<AssessmentChoice> options;
  final DateTime expiresAt;
}

class AssessmentSkillResult {
  const AssessmentSkillResult(
    this.skillId,
    this.evidenceCount,
    this.status,
    this.theta,
    this.sd,
  );
  final String skillId, status;
  final int evidenceCount;
  final double? theta, sd;
}

class ExploratoryObservation {
  const ExploratoryObservation(this.skillId, this.answered, this.correct);
  final String skillId;
  final int answered, correct;
}

class AssessmentSession {
  const AssessmentSession({
    required this.id,
    required this.goalId,
    required this.status,
    required this.answeredCount,
    required this.measurementMode,
    required this.resultAvailable,
    required this.expiresAt,
    required this.results,
    this.question,
    this.stopReason,
    this.exploratorySummary = const [],
  });
  final String id, goalId, status, measurementMode;
  final int answeredCount;
  final bool resultAvailable;
  final DateTime expiresAt;
  final AssessmentQuestion? question;
  final String? stopReason;
  final List<AssessmentSkillResult> results;
  final List<ExploratoryObservation> exploratorySummary;
  bool get terminal => status == 'COMPLETED' || status == 'CANCELLED';
}

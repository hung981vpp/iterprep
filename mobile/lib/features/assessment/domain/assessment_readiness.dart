class AssessmentReadiness {
  const AssessmentReadiness({
    required this.ready,
    required this.reason,
    this.code,
  });
  final bool ready;
  final String reason;
  final String? code;

  bool get exploratory => code == 'exploratory_ready';
}

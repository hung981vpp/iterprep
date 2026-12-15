enum CompetencyAvailability { published, empty, insufficient, stale }

class CompetencySkill {
  const CompetencySkill({
    required this.id,
    required this.name,
    required this.status,
    required this.evidenceCount,
    required this.target,
    this.theta,
    this.sd,
  });
  final String id, name, status;
  final int evidenceCount;
  final double target;
  final double? theta, sd;
}

class CompetencyProfile {
  const CompetencyProfile({
    required this.availability,
    this.skills = const [],
    this.assessmentId,
  });
  final CompetencyAvailability availability;
  final List<CompetencySkill> skills;
  final String? assessmentId;
}

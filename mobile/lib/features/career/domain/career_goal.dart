/// Selected career target. Serialization and persistence belong to data adapters.
class CareerGoal {
  const CareerGoal({
    required this.role,
    required this.level,
    required this.technology,
    this.frameworkId,
    this.id,
    this.version,
    this.isCurrent = false,
  });
  final String role;
  final String level;
  final String technology;
  final String? frameworkId;
  final String? id;
  final int? version;
  final bool isCurrent;
}

/// Selected career target. Serialization and persistence belong to data adapters.
class CareerGoal {
  const CareerGoal({
    required this.role,
    required this.level,
    required this.technology,
  });
  final String role;
  final String level;
  final String technology;
}

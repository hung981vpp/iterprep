import 'career_goal.dart';

class CareerFramework {
  const CareerFramework({
    required this.id,
    required this.role,
    required this.level,
    required this.technology,
    required this.version,
    required this.skills,
  });
  final String id, role, level, technology;
  final int version;
  final List<String> skills;

  CareerGoal get goal => CareerGoal(
    role: role,
    level: level,
    technology: technology,
    frameworkId: id,
    version: version,
  );
}

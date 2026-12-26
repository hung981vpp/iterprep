import 'career_goal.dart';

class CareerFramework {
  const CareerFramework({
    required this.id,
    this.careerRoleId,
    required this.role,
    required this.level,
    required this.technology,
    required this.version,
    required this.skills,
    this.exploratory = false,
  });
  final String id, role, level, technology;
  final String? careerRoleId;
  final int version;
  final List<String> skills;
  final bool exploratory;

  CareerGoal get goal => CareerGoal(
    role: role,
    level: level,
    technology: technology,
    frameworkId: id,
    version: version,
  );
}

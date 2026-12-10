import 'career_goal.dart';
import 'career_framework.dart';

class CareerCatalog {
  const CareerCatalog({
    required this.technologies,
    required this.skills,
    this.levels = const ['Intern', 'Fresher'],
    this.frameworks = const [],
  });
  final Map<String, List<String>> technologies;
  final Map<String, List<String>> skills;
  final List<String> levels;
  final List<CareerFramework> frameworks;

  factory CareerCatalog.published(List<CareerFramework> frameworks) =>
      CareerCatalog(
        frameworks: frameworks,
        levels: frameworks.map((f) => f.level).toSet().toList(),
        technologies: {
          for (final role in frameworks.map((f) => f.role).toSet())
            role: frameworks
                .where((f) => f.role == role)
                .map((f) => f.technology)
                .toSet()
                .toList(),
        },
        skills: const {},
      );

  List<String> levelsFor(String role) => frameworks.isEmpty
      ? levels
      : frameworks
            .where((f) => f.role == role)
            .map((f) => f.level)
            .toSet()
            .toList();
  List<String> technologiesForRoleId(String roleId, String level) => frameworks
      .where((f) => f.careerRoleId == roleId && f.level == level)
      .map((f) => f.technology)
      .toSet()
      .toList();

  List<String> technologiesAt(String role, String level) => frameworks.isEmpty
      ? technologiesFor(role)
      : frameworks
            .where((f) => f.role == role && f.level == level)
            .map((f) => f.technology)
            .toSet()
            .toList();
  List<String> goalSkills(CareerGoal goal) => frameworks.isEmpty
      ? skillsFor(goal.role)
      : frameworks.where((f) => f.id == goal.frameworkId).first.skills;

  CareerGoal? choose({String? role, String? level, String? technology}) {
    if (roles.isEmpty) return null;
    final selectedRole = roles.contains(role) ? role! : roles.first;
    final availableLevels = levelsFor(selectedRole);
    final selectedLevel = availableLevels.contains(level)
        ? level!
        : availableLevels.first;
    final options = technologiesAt(selectedRole, selectedLevel);
    final selectedTech = options.contains(technology)
        ? technology!
        : options.first;
    if (frameworks.isEmpty) {
      return CareerGoal(
        role: selectedRole,
        level: selectedLevel,
        technology: selectedTech,
      );
    }
    // Prefer the newest published version for a newly selected combination.
    final matches =
        frameworks
            .where(
              (f) =>
                  f.role == selectedRole &&
                  f.level == selectedLevel &&
                  f.technology == selectedTech,
            )
            .toList()
          ..sort((a, b) => b.version.compareTo(a.version));
    return matches.first.goal;
  }

  List<String> get roles => technologies.keys.toList(growable: false);
  List<String> technologiesFor(String role) => technologies[role] ?? const [];
  List<String> skillsFor(String role) => skills[role] ?? const [];
  bool accepts(CareerGoal goal) =>
      (frameworks.isEmpty || frameworks.any((f) => f.id == goal.frameworkId)) &&
      levels.contains(goal.level) &&
      technologiesFor(goal.role).contains(goal.technology);
}

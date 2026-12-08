import 'career_goal.dart';

class CareerCatalog {
  const CareerCatalog({
    required this.technologies,
    required this.skills,
    this.levels = const ['Intern', 'Fresher'],
  });
  final Map<String, List<String>> technologies;
  final Map<String, List<String>> skills;
  final List<String> levels;

  List<String> get roles => technologies.keys.toList(growable: false);
  List<String> technologiesFor(String role) => technologies[role] ?? const [];
  List<String> skillsFor(String role) => skills[role] ?? const [];
  bool accepts(CareerGoal goal) =>
      levels.contains(goal.level) &&
      technologiesFor(goal.role).contains(goal.technology);
}

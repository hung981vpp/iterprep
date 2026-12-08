import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/preferences.dart';

const careerTechnologies = <String, List<String>>{
  'Backend Developer': ['Python', 'Node.js', 'Java'],
  'Frontend Developer': ['React', 'Vue', 'Angular'],
  'Fullstack Developer': ['React / Node.js', 'React / Python'],
  'Mobile Developer': ['Flutter', 'React Native'],
  'QA / Tester': ['Manual Testing', 'Automation Testing'],
};

class CareerGoal {
  const CareerGoal({
    required this.role,
    required this.level,
    required this.technology,
  });
  final String role;
  final String level;
  final String technology;
  List<String> get skills => switch (role) {
    'Backend Developer' => [
      'HTTP & REST API',
      'SQL',
      'Lập trình hướng đối tượng',
    ],
    'Frontend Developer' => ['HTML & CSS', 'JavaScript', 'Web accessibility'],
    'Fullstack Developer' => ['JavaScript', 'HTTP & REST API', 'SQL'],
    'Mobile Developer' => [
      'Quản lý trạng thái',
      'Vòng đời ứng dụng',
      'HTTP & REST API',
    ],
    _ => ['Thiết kế kiểm thử', 'Báo cáo lỗi', 'Kiểm thử API'],
  };
  Map<String, String> toJson() => {
    'role': role,
    'level': level,
    'technology': technology,
  };
  static CareerGoal? decode(String? value) {
    if (value == null) return null;
    try {
      final data = jsonDecode(value) as Map<String, dynamic>;
      final role = data['role'] as String;
      final level = data['level'] as String;
      final technology = data['technology'] as String;
      if (!(careerTechnologies[role]?.contains(technology) ?? false) ||
          !['Intern', 'Fresher'].contains(level)) {
        return null;
      }
      return CareerGoal(role: role, level: level, technology: technology);
    } catch (_) {
      return null;
    }
  }
}

final goalProvider = NotifierProvider<GoalController, CareerGoal?>(
  GoalController.new,
);

class GoalController extends Notifier<CareerGoal?> {
  @override
  CareerGoal? build() =>
      CareerGoal.decode(ref.read(preferencesProvider).getString('goal.v1'));
  Future<void> save(CareerGoal goal) async {
    final saved = await ref
        .read(preferencesProvider)
        .setString('goal.v1', jsonEncode(goal.toJson()));
    if (!saved) throw StateError('Không lưu được mục tiêu. Vui lòng thử lại.');
    state = goal;
  }
}

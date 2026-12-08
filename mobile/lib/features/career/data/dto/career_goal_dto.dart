import 'package:json_annotation/json_annotation.dart';

import '../../domain/career_goal.dart';

part 'career_goal_dto.g.dart';

@JsonSerializable()
class CareerGoalDto {
  const CareerGoalDto({
    required this.role,
    required this.level,
    required this.technology,
  });
  final String role;
  final String level;
  final String technology;

  factory CareerGoalDto.fromJson(Map<String, dynamic> json) =>
      _$CareerGoalDtoFromJson(json);
  Map<String, dynamic> toJson() => _$CareerGoalDtoToJson(this);
  factory CareerGoalDto.fromDomain(CareerGoal goal) => CareerGoalDto(
    role: goal.role,
    level: goal.level,
    technology: goal.technology,
  );
  CareerGoal toDomain() =>
      CareerGoal(role: role, level: level, technology: technology);
}

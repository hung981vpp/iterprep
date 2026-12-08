// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'career_goal_dto.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

CareerGoalDto _$CareerGoalDtoFromJson(Map<String, dynamic> json) =>
    CareerGoalDto(
      role: json['role'] as String,
      level: json['level'] as String,
      technology: json['technology'] as String,
    );

Map<String, dynamic> _$CareerGoalDtoToJson(CareerGoalDto instance) =>
    <String, dynamic>{
      'role': instance.role,
      'level': instance.level,
      'technology': instance.technology,
    };

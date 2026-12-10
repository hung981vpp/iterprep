import 'dart:convert';

import '../domain/career_catalog.dart';
import '../domain/career_goal.dart';
import '../domain/career_repository.dart';
import '../domain/career_role.dart';
import 'dto/career_goal_dto.dart';
import 'sources/career_local_source.dart';

class CareerRepositoryImpl implements CareerRepository {
  const CareerRepositoryImpl({required this.source, required this.catalog});
  final CareerLocalSource source;
  final CareerCatalog catalog;
  @override
  Future<CareerGoal?> refreshGoal() async => loadGoal();
  @override
  Future<CareerCatalog> fetchCatalog() async => catalog;
  // Legacy local goals do not contain server-issued role IDs.
  @override
  Future<List<CareerRole>> fetchRoles() async => const [];
  @override
  Future<List<CareerGoal>> history() async => [?loadGoal()];

  @override
  CareerGoal? loadGoal() {
    final value = source.readGoal();
    if (value == null) return null;
    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return null;
      final goal = CareerGoalDto.fromJson(json).toDomain();
      return catalog.accepts(goal) ? goal : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  Future<void> saveGoal(CareerGoal goal) async {
    if (!catalog.accepts(goal)) throw ArgumentError('Mục tiêu không hợp lệ.');
    await source.writeGoal(jsonEncode(CareerGoalDto.fromDomain(goal).toJson()));
  }
}

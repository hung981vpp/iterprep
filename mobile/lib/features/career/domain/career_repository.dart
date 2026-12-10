import 'career_goal.dart';
import 'career_catalog.dart';
import 'career_role.dart';

abstract interface class CareerRepository {
  /// Read the confirmed in-memory goal without starting network work.
  CareerGoal? loadGoal();
  Future<CareerGoal?> refreshGoal();
  Future<CareerCatalog> fetchCatalog();
  Future<List<CareerRole>> fetchRoles();
  Future<List<CareerGoal>> history();
  Future<void> saveGoal(CareerGoal goal);
}

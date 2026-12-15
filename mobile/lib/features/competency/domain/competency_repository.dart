import '../../career/domain/career_goal.dart';
import 'competency_profile.dart';

abstract interface class CompetencyRepository {
  Future<CompetencyProfile> load(CareerGoal goal);
}

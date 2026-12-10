import 'dart:async';

import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/career/domain/career_framework.dart';

class FakeOnboardingRepository implements CareerRepository {
  static const frontendRole = CareerRole(
    id: 'frontend-role',
    code: 'frontend_developer',
    name: 'Frontend Developer',
  );
  List<CareerRole> roleOptions = const [
    frontendRole,
    CareerRole(
      id: 'backend-role',
      code: 'backend_developer',
      name: 'Backend Developer',
    ),
    CareerRole(
      id: 'fullstack-role',
      code: 'fullstack_developer',
      name: 'Fullstack Developer',
    ),
    CareerRole(
      id: 'mobile-role',
      code: 'mobile_developer',
      name: 'Mobile Developer',
    ),
    CareerRole(id: 'qa-role', code: 'qa_tester', name: 'QA / Tester'),
  ];
  bool failRoles = false;
  int roleReads = 0;
  Completer<void>? pendingRoles;
  @override
  Future<List<CareerRole>> fetchRoles() async {
    roleReads++;
    await pendingRoles?.future;
    if (failRoles) throw StateError('Role catalog unavailable');
    return roleOptions;
  }

  CareerGoal? current;
  bool failRead = false;
  bool failSave = false;
  int saves = 0;
  Completer<void>? pendingSave;
  CareerCatalog catalog = CareerCatalog.published(const [
    CareerFramework(
      id: 'frontend-v1',
      careerRoleId: 'frontend-role',
      role: 'Frontend Developer',
      level: 'Fresher',
      technology: 'React',
      version: 1,
      skills: ['JavaScript'],
    ),
    CareerFramework(
      id: 'backend-v1',
      careerRoleId: 'backend-role',
      role: 'Backend Developer',
      level: 'Intern',
      technology: 'Python',
      version: 1,
      skills: ['HTTP'],
    ),
  ]);

  @override
  CareerGoal? loadGoal() => current;
  @override
  Future<CareerGoal?> refreshGoal() async {
    if (failRead) throw StateError('Network unavailable');
    return current;
  }

  @override
  Future<CareerCatalog> fetchCatalog() async => catalog;
  @override
  Future<List<CareerGoal>> history() async => [?current];
  @override
  Future<void> saveGoal(CareerGoal goal) async {
    saves++;
    await pendingSave?.future;
    if (failSave) throw StateError('Save failed');
    current = goal;
  }
}

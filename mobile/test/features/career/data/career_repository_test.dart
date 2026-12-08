import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracnghiem247/features/career/data/career_repository_impl.dart';
import 'package:tracnghiem247/features/career/data/sources/career_local_source.dart';
import 'package:tracnghiem247/features/career/domain/career_catalog.dart';
import 'package:tracnghiem247/features/career/domain/career_goal.dart';

const catalog = CareerCatalog(
  technologies: {
    'Backend Developer': ['Python'],
    'Frontend Developer': ['React'],
  },
  skills: {},
);

Future<CareerRepositoryImpl> repositoryWith(String? saved) async {
  SharedPreferences.setMockInitialValues({'goal.v1': ?saved});
  return CareerRepositoryImpl(
    source: CareerLocalSource(await SharedPreferences.getInstance()),
    catalog: catalog,
  );
}

void main() {
  test('Previously saved goal.v1 data remains readable', () async {
    final repository = await repositoryWith(
      '{"role":"Backend Developer","level":"Fresher","technology":"Python"}',
    );
    final goal = repository.loadGoal();
    expect(goal?.role, 'Backend Developer');
    expect(goal?.level, 'Fresher');
    expect(goal?.technology, 'Python');
  });

  test('Corrupt and out-of-catalog cache is treated as no selection', () async {
    for (final saved in [
      'not json',
      '[]',
      '{"role":42}',
      '{"role":"Backend Developer","level":"Junior","technology":"Python"}',
      '{"role":"Backend Developer","level":"Intern","technology":"React"}',
    ]) {
      final repository = await repositoryWith(saved);
      expect(repository.loadGoal(), isNull, reason: saved);
    }
  });

  test('Saved goal survives reconstructing the repository', () async {
    final repository = await repositoryWith(null);
    await repository.saveGoal(
      const CareerGoal(
        role: 'Frontend Developer',
        level: 'Intern',
        technology: 'React',
      ),
    );
    final stored = repository.source.readGoal();
    expect(jsonDecode(stored!), {
      'role': 'Frontend Developer',
      'level': 'Intern',
      'technology': 'React',
    });
    final reloaded = CareerRepositoryImpl(
      source: repository.source,
      catalog: catalog,
    );
    expect(reloaded.loadGoal()?.technology, 'React');
  });

  test('Invalid goal never overwrites a previously saved goal', () async {
    final repository = await repositoryWith(
      '{"role":"Backend Developer","level":"Fresher","technology":"Python"}',
    );
    final before = repository.source.readGoal();
    await expectLater(
      repository.saveGoal(
        const CareerGoal(
          role: 'Backend Developer',
          level: 'Fresher',
          technology: 'React',
        ),
      ),
      throwsArgumentError,
    );
    expect(repository.source.readGoal(), before);
  });
}

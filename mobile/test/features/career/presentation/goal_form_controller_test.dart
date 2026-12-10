import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/features/career/career.dart';
import 'package:iterprep/features/career/presentation/goal_form_controller.dart';

class FakeCareerRepository implements CareerRepository {
  static const catalog = CareerCatalog(
    technologies: {
      'Backend Developer': ['Python', 'Node.js'],
      'Frontend Developer': ['React'],
    },
    skills: {},
  );
  CareerGoal? saved = const CareerGoal(
    role: 'Backend Developer',
    level: 'Fresher',
    technology: 'Python',
  );
  bool fail = false;
  Completer<void>? pending;
  int saveCalls = 0;
  @override
  CareerGoal? loadGoal() => saved;
  @override
  Future<List<CareerRole>> fetchRoles() async => const [];
  @override
  Future<CareerGoal?> refreshGoal() async => saved;
  @override
  Future<CareerCatalog> fetchCatalog() async => catalog;
  @override
  Future<List<CareerGoal>> history() async => [?saved];
  @override
  Future<void> saveGoal(CareerGoal goal) async {
    saveCalls++;
    if (pending != null) await pending!.future;
    if (fail) throw StateError('Storage failure');
    saved = goal;
  }
}

ProviderContainer formContainer(FakeCareerRepository repository) {
  final container = ProviderContainer(
    overrides: [
      careerRepositoryProvider.overrideWithValue(repository),
      careerCatalogProvider.overrideWithValue(FakeCareerRepository.catalog),
    ],
  );
  final subscription = container.listen(goalFormProvider, (_, _) {});
  addTearDown(() {
    subscription.close();
    container.dispose();
  });
  return container;
}

void main() {
  test('Changing role resets an incompatible technology', () {
    final container = formContainer(FakeCareerRepository());
    final controller = container.read(goalFormProvider.notifier);
    controller.selectTechnology('Node.js');
    controller.selectRole('Frontend Developer');
    expect(container.read(goalFormProvider).goal!.technology, 'React');
    expect(container.read(goalProvider)?.technology, 'Python');
  });

  test(
    'Failed save keeps the previous goal and exposes a recoverable form error',
    () async {
      final repository = FakeCareerRepository()..fail = true;
      final container = formContainer(repository);
      final controller = container.read(goalFormProvider.notifier);
      controller.selectRole('Frontend Developer');
      expect(await controller.save(), isFalse);
      expect(container.read(goalFormProvider).error, isNotNull);
      expect(container.read(goalFormProvider).saving, isFalse);
      expect(container.read(goalProvider)?.role, 'Backend Developer');
      repository.fail = false;
      expect(await controller.save(), isTrue);
      expect(container.read(goalProvider)?.role, 'Frontend Developer');
      expect(container.read(goalFormProvider).error, isNull);
    },
  );

  test(
    'Repeated taps share one pending write and freeze the submitted draft',
    () async {
      final repository = FakeCareerRepository()..pending = Completer<void>();
      final container = formContainer(repository);
      final controller = container.read(goalFormProvider.notifier);
      controller.selectRole('Frontend Developer');
      final first = controller.save();
      expect(container.read(goalFormProvider).saving, isTrue);
      expect(await controller.save(), isFalse);
      controller.selectRole('Backend Developer');
      expect(container.read(goalFormProvider).goal!.role, 'Frontend Developer');
      expect(repository.saveCalls, 1);
      repository.pending!.complete();
      expect(await first, isTrue);
      expect(container.read(goalProvider)?.role, 'Frontend Developer');
    },
  );
}

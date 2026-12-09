import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracnghiem247/core/network/api_client.dart';
import 'package:tracnghiem247/features/auth/auth_providers.dart';
import 'package:tracnghiem247/features/career/career_providers.dart';
import 'package:tracnghiem247/features/career/data/remote_career_repository.dart';
import 'package:tracnghiem247/features/career/domain/career_goal.dart';
import 'package:tracnghiem247/features/career/presentation/goal_controller.dart';

import '../../../support/api_adapter.dart';
import '../../../support/fake_auth_repository.dart';

Map<String, dynamic> framework(String id, String level) => {
  'id': id,
  'role': 'Backend Developer',
  'level': level,
  'technology_name': 'Python',
  'version': 1,
  'skills': [
    {'name': 'SQL'},
  ],
};
Map<String, dynamic> goal(String id, {bool current = true}) => {
  'id': 'goal-$id',
  'is_current': current,
  'framework': framework(id, 'FRESHER'),
};
RemoteCareerRepository repository(
  ApiAdapter adapter,
  FakeAuthRepository auth,
) => RemoteCareerRepository(
  ApiClient(
    Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
      ..httpClientAdapter = adapter,
    auth,
    'learner-1',
  ),
);

void main() {
  test('Paginates catalog and only offers role/level/technology combinations from published API', () async {
    final auth = FakeAuthRepository()..signedIn();
    addTearDown(auth.dispose);
    final adapter = ApiAdapter(
      (request) => request.queryParameters['cursor'] == null
          ? jsonResponse({
              'items': [framework('f1', 'INTERN')],
              'next_cursor': 'f1',
            })
          : jsonResponse({
              'items': [framework('f2', 'JUNIOR')],
              'next_cursor': null,
            }),
    );
    final catalog = await repository(adapter, auth).fetchCatalog();
    expect(adapter.requests.length, 2);
    expect(catalog.levelsFor('Backend Developer'), ['Intern', 'Junior']);
    expect(
      catalog.choose(role: 'Backend Developer', level: 'Junior')?.frameworkId,
      'f2',
    );
    expect(catalog.goalSkills(catalog.choose()!), ['SQL']);
  });

  test('Retry reuses idempotency key and reads current goal after replayed receipt', () async {
    final auth = FakeAuthRepository()..signedIn();
    addTearDown(auth.dispose);
    var writes = 0;
    final adapter = ApiAdapter((request) {
      if (request.method == 'POST') {
        if (++writes == 1) {
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionTimeout,
          );
        }
        return jsonResponse(
          goal('f1'),
        ); // Receipt can describe an earlier goal.
      }
      return jsonResponse({
        'items': [goal('f1', current: false), goal('f2')],
        'next_cursor': null,
      });
    });
    final repo = repository(adapter, auth);
    const selected = CareerGoal(
      role: 'Backend Developer',
      level: 'Fresher',
      technology: 'Python',
      frameworkId: 'f1',
    );
    await expectLater(repo.saveGoal(selected), throwsA(isA<ApiFailure>()));
    await repo.saveGoal(selected);
    final writesList = adapter.requests
        .where((r) => r.method == 'POST')
        .toList();
    final key = writesList.first.headers['Idempotency-Key'];
    expect(
      key,
      matches(
        RegExp(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
        ),
      ),
    );
    expect(writesList.last.headers['Idempotency-Key'], key);
    expect(writesList.last.data, {'framework_id': 'f1'});
    expect(repo.loadGoal()?.frameworkId, 'f2');
  });

  test(
    'An earlier refresh response cannot overwrite a newer confirmed goal',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final old = Completer<ResponseBody>();
      final started = Completer<void>();
      var reads = 0;
      final adapter = ApiAdapter((_) {
        if (++reads == 1) {
          started.complete();
          return old.future;
        }
        return jsonResponse({
          'items': [goal('f2')],
          'next_cursor': null,
        });
      });
      final repo = repository(adapter, auth);
      final earlier = repo.refreshGoal();
      await started.future;
      await repo.refreshGoal();
      old.complete(
        jsonResponse({
          'items': [goal('f1')],
          'next_cursor': null,
        }),
      );
      await earlier;
      expect(repo.loadGoal()?.frameworkId, 'f2');
    },
  );

  test(
    'Logout replaces repositories and clears previous private in-memory goal',
    () async {
      final auth = FakeAuthRepository()..signedIn();
      addTearDown(auth.dispose);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = ApiAdapter(
          (_) => jsonResponse({
            'items': [goal('f1')],
            'next_cursor': null,
          }),
        );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          apiClientProvider.overrideWith(
            (ref) => ApiClient(dio, auth, ref.watch(apiUserIdProvider)),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(goalProvider, (_, _) {});
      addTearDown(subscription.close);
      await container.read(goalRefreshProvider.future);
      expect(container.read(goalProvider)?.frameworkId, 'f1');
      await auth.signOut();
      await container.pump();
      expect(container.read(goalProvider), isNull);
    },
  );
}

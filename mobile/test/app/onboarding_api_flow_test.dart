import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/career/presentation/onboarding_screen.dart';
import 'package:iterprep/features/career/presentation/goal_controller.dart';

import '../support/api_adapter.dart';
import '../support/fake_auth_repository.dart';

const publishedFramework = {
  'id': 'backend-python-intern-v1',
  'career_role_id': 'backend-role',
  'role': 'Backend Developer',
  'level': 'INTERN',
  'technology': 'python',
  'technology_name': 'Python',
  'version': 1,
  'skills': [
    {'id': 'http', 'name': 'HTTP và REST API'},
  ],
};

void main() {
  testWidgets(
    'Onboarding retries a lost acknowledgement and restores the server goal in a new app',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({'goal.v1': 'preserve-legacy'});
      Map<String, dynamic>? serverGoal;
      final receiptKeys = <String>[];
      var serverWrites = 0;
      final adapter = ApiAdapter((request) {
        if (request.uri.path.endsWith('/catalog/roles')) {
          return jsonResponse([
            {
              'id': 'backend-role',
              'code': 'backend_developer',
              'name': 'Backend Developer',
            },
          ]);
        }
        if (request.uri.path.endsWith('/catalog/frameworks')) {
          return jsonResponse({
            'items': [publishedFramework],
            'next_cursor': null,
          });
        }
        if (request.method == 'POST') {
          expect(request.data, {'framework_id': 'backend-python-intern-v1'});
          final key = request.headers['Idempotency-Key'] as String;
          receiptKeys.add(key);
          if (serverGoal == null) {
            serverWrites++;
            serverGoal = {
              'id': 'saved-goal',
              'is_current': true,
              'framework': publishedFramework,
            };
            // The transaction committed but its acknowledgement never reached the client.
            throw DioException(
              requestOptions: request,
              type: DioExceptionType.connectionTimeout,
            );
          }
          return jsonResponse(serverGoal!);
        }
        return jsonResponse({
          'items': [?serverGoal],
          'next_cursor': null,
        });
      });

      Future<(ProviderContainer, Future<void> Function())> openApp() async {
        final auth = FakeAuthRepository()..signedIn();
        final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
          ..httpClientAdapter = adapter;
        final container = ProviderContainer(
          overrides: [
            preferencesProvider.overrideWithValue(
              await SharedPreferences.getInstance(),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            apiClientProvider.overrideWith(
              (ref) => ApiClient(dio, auth, ref.watch(apiUserIdProvider)),
            ),
          ],
        );
        var closed = false;
        Future<void> close() async {
          if (closed) return;
          closed = true;
          container.dispose();
          dio.close();
          await auth.dispose();
        }

        addTearDown(close);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const IterPrepApp(),
          ),
        );
        await tester.pumpAndSettle();
        return (container, close);
      }

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      final (first, closeFirst) = await openApp();
      expect(find.byType(CareerOnboardingScreen), findsOneWidget);
      await tap('Backend Developer');
      await tap('Tiếp tục');
      await tap('Intern');
      await tap('Tiếp tục');
      await tap('Python');
      await tap('Hoàn tất');
      expect(
        first.read(routerProvider).routeInformationProvider.value.uri.path,
        '/onboarding',
      );
      expect(find.textContaining('Chưa kết nối được máy chủ'), findsOneWidget);
      expect(serverWrites, 1);
      await tap('Hoàn tất');
      expect(receiptKeys.length, 2);
      expect(receiptKeys[0], receiptKeys[1]);
      expect(serverWrites, 1);
      expect(
        first.read(routerProvider).routeInformationProvider.value.uri.path,
        '/home',
      );
      expect(first.read(goalProvider)?.id, 'saved-goal');
      expect(find.text('Intern · Python'), findsOneWidget);

      // A fresh ProviderContainer/repository has no remembered goal. It must read the server.
      await tester.pumpWidget(const SizedBox.shrink());
      await closeFirst();
      final (reopened, _) = await openApp();
      expect(
        reopened.read(routerProvider).routeInformationProvider.value.uri.path,
        '/home',
      );
      expect(find.byType(CareerOnboardingScreen), findsNothing);
      expect(
        reopened.read(goalProvider)?.frameworkId,
        'backend-python-intern-v1',
      );
      expect(
        reopened.read(preferencesProvider).getString('goal.v1'),
        'preserve-legacy',
      );
      expect(find.text('Intern · Python'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

import 'dart:async';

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
import 'package:iterprep/features/career/presentation/goal_controller.dart';

import '../support/api_adapter.dart';
import '../support/fake_auth_repository.dart';

const legacyGoal =
    '{"role":"Backend Developer","level":"Fresher","technology":"Python"}';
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

Future<ProviderContainer> mount(WidgetTester tester, ApiAdapter adapter) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({'goal.v1': legacyGoal});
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
  addTearDown(() async {
    container.dispose();
    dio.close();
    await auth.dispose();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const IterPrepApp()),
  );
  // These tests exercise individual API screens; entry routing has its own tests.
  container.read(routerProvider).go('/home');
  await tester.pumpAndSettle();
  return container;
}

Future<void> tapVisible(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.4);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Empty published catalog cannot save or silently import legacy preview goal',
    (tester) async {
      final container = await mount(
        tester,
        ApiAdapter((_) => jsonResponse({'items': [], 'next_cursor': null})),
      );
      container.read(routerProvider).go('/goal');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Chưa có khung năng lực được công bố'),
        findsOneWidget,
      );
      expect(find.text('Lưu mục tiêu'), findsNothing);
      expect(container.read(goalProvider), isNull);
      expect(
        container.read(preferencesProvider).getString('goal.v1'),
        legacyGoal,
      );
    },
  );

  testWidgets(
    'Choose a published combination, save through API, show history and keep assessment closed',
    (tester) async {
      String? saved;
      final adapter = ApiAdapter((request) {
        if (request.uri.path.endsWith('/assessments/current')) {
          return jsonResponse(null);
        }
        if (request.uri.path.endsWith('/assessment-readiness')) {
          return jsonResponse({
            'ready': false,
            'code': 'candidate_pool_insufficient',
            'missing_skills': [],
          });
        }
        if (request.uri.path.endsWith('/catalog/frameworks')) {
          return jsonResponse({
            'items': [framework('f1', 'INTERN'), framework('f2', 'JUNIOR')],
            'next_cursor': null,
          });
        }
        final goal = {
          'id': 'g2',
          'is_current': true,
          'framework': framework('f2', 'JUNIOR'),
        };
        if (request.method == 'POST') {
          saved = (request.data as Map)['framework_id'] as String;
          return jsonResponse(goal);
        }
        return jsonResponse({
          'items': [if (saved != null) goal],
          'next_cursor': null,
        });
      });
      final container = await mount(tester, adapter);
      container.read(routerProvider).go('/goal');
      await tester.pumpAndSettle();
      await tapVisible(tester, 'Intern');
      await tester.tap(
        find.widgetWithText(CupertinoActionSheetAction, 'Junior'),
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, 'Lưu mục tiêu');
      expect(saved, 'f2');
      expect(container.read(goalProvider)?.level, 'Junior');
      expect(
        container.read(preferencesProvider).getString('goal.v1'),
        legacyGoal,
      );
      container.read(routerProvider).go('/goal/history');
      await tester.pumpAndSettle();
      expect(find.text('MỤC TIÊU HIỆN TẠI'), findsOneWidget);
      container.read(routerProvider).go('/assessment');
      await tester.pumpAndSettle();
      final button = tester.widget<CupertinoButton>(
        find.ancestor(
          of: find.text('Đánh giá chưa mở'),
          matching: find.byType(CupertinoButton),
        ),
      );
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Edit DB display name, prevent duplicate writes and refresh account summary',
    (tester) async {
      var name = 'Tên từ DB';
      var writes = 0;
      final pending = Completer<void>();
      final adapter = ApiAdapter((request) async {
        if (!request.uri.path.endsWith('/me')) {
          return jsonResponse({'items': [], 'next_cursor': null});
        }
        if (request.method == 'PATCH') {
          writes++;
          await pending.future;
          name = (request.data as Map)['display_name'] as String;
        }
        return jsonResponse({
          'id': 'learner-1',
          'display_name': name,
          'email': 'learner@example.test',
          'roles': ['learner'],
        });
      });
      final container = await mount(tester, adapter);
      container.read(routerProvider).go('/profile/account');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CupertinoTextField>(find.byType(CupertinoTextField))
            .controller
            ?.text,
        name,
      );
      await tester.enterText(find.byType(CupertinoTextField), '  Tên đã sửa  ');
      await tester.ensureVisible(find.text('Lưu tên'));
      final savePosition = tester.getCenter(find.text('Lưu tên'));
      await tester.tap(find.text('Lưu tên'));
      await tester.pump();
      await tester.tapAt(savePosition);
      await tester.pump();
      pending.complete();
      await tester.pumpAndSettle();
      expect(writes, 1);
      if (find.text('Đã hiểu').evaluate().isNotEmpty) {
        await tester.tap(find.text('Đã hiểu'));
        await tester.pumpAndSettle();
      }
      container.read(routerProvider).go('/profile');
      await tester.pumpAndSettle();
      expect(find.text('Tên đã sửa'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

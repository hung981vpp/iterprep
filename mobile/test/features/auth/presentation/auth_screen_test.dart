import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iterprep/app/app.dart';
import 'package:iterprep/app/router.dart';
import 'package:iterprep/core/storage/preferences_provider.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/career/career.dart';

import '../../../support/fake_auth_repository.dart';

void main() {
  testWidgets(
    'Google and GitHub callbacks update the account; sign-out clears it',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final repository = FakeAuthRepository();
      final container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(preferences),
          authRepositoryProvider.overrideWithValue(repository),
          goalRefreshProvider.overrideWith(
            (ref) async => const CareerGoal(
              role: 'Backend Developer',
              level: 'Fresher',
              technology: 'Python',
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const IterPrepApp(),
        ),
      );
      container.read(routerProvider).go('/login');
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoTextField), findsNothing);
      expect(find.text('Đăng nhập với Google'), findsOneWidget);
      expect(find.text('Đăng nhập với GitHub'), findsOneWidget);
      await tester.tap(find.text('Đăng nhập với Google'));
      await tester.pumpAndSettle();
      expect(repository.providers, [SignInProvider.google]);
      expect(find.text('Bạn đã đăng nhập thành công.'), findsNothing);
      await tester.ensureVisible(find.text('Thử lại đăng nhập'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại đăng nhập'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Đăng nhập với GitHub'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng nhập với GitHub'));
      await tester.pumpAndSettle();
      expect(repository.providers.last, SignInProvider.github);
      repository.signedIn();
      await tester.pump();
      await tester.pump();
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      expect(find.text('Đăng nhập với Google'), findsOneWidget);
      expect(find.text('Đăng nhập với GitHub'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(CupertinoActivityIndicator)).dy,
        greaterThan(tester.getBottomLeft(find.text('Đăng nhập với GitHub')).dy),
      );
      expect(find.text('Chào mừng trở lại'), findsNothing);
      expect(find.text('Bạn đã đăng nhập thành công.'), findsNothing);
      expect(find.text('Về trang cá nhân'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/login',
      );
      // Refreshing the same account must not restart the short loading delay.
      repository.signedIn();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/home',
      );
      container.read(routerProvider).go('/profile');
      await tester.pumpAndSettle();
      expect(find.text('Người học'), findsOneWidget);
      expect(find.text('learner@example.com'), findsOneWidget);
      await tester.ensureVisible(find.text('Đăng xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng xuất'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('Đăng xuất'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đăng nhập với Google'), findsOneWidget);
      expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/login',
      );
      expect(find.text('learner@example.com'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

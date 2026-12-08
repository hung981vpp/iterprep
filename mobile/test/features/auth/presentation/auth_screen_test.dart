import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracnghiem247/app/app.dart';
import 'package:tracnghiem247/app/router.dart';
import 'package:tracnghiem247/core/storage/preferences_provider.dart';
import 'package:tracnghiem247/features/auth/auth_providers.dart';
import 'package:tracnghiem247/features/auth/domain/auth_repository.dart';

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
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TracNghiemApp(),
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
      await tester.pumpAndSettle();
      expect(find.text('Bạn đã đăng nhập thành công.'), findsOneWidget);
      await tester.ensureVisible(find.text('Về trang cá nhân'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Về trang cá nhân'));
      await tester.pumpAndSettle();
      expect(find.text('Người học'), findsOneWidget);
      expect(find.text('learner@example.com'), findsOneWidget);
      await tester.ensureVisible(find.text('Đăng xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đăng xuất'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa đăng nhập'), findsOneWidget);
      expect(find.text('learner@example.com'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

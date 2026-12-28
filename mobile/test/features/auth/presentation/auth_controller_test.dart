import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/auth/presentation/auth_controller.dart';

import '../../../support/fake_auth_repository.dart';

void main() {
  late FakeAuthRepository repository;
  late ProviderContainer container;
  setUp(() async {
    repository = FakeAuthRepository();
    container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    container.listen(authActionProvider, (_, _) {});
    await container.read(authSessionProvider.future);
  });
  tearDown(() async {
    container.dispose();
    await repository.dispose();
  });

  test(
    'Native cancellation clears busy/waiting without an error and allows retry',
    () async {
      repository.cancelSignIn = true;
      final controller = container.read(authActionProvider.notifier);
      await controller.signIn(SignInProvider.google);
      expect(container.read(authActionProvider).busy, isFalse);
      expect(container.read(authActionProvider).waiting, isFalse);
      expect(container.read(authActionProvider).message, isNull);
      repository.cancelSignIn = false;
      await controller.signIn(SignInProvider.github);
      expect(repository.providers, [
        SignInProvider.google,
        SignInProvider.github,
      ]);
      expect(container.read(authActionProvider).waiting, isTrue);
    },
  );

  test(
    'Browser launch is not a login; duplicate launches are blocked',
    () async {
      repository.launch = Completer<void>();
      final controller = container.read(authActionProvider.notifier);
      final pending = controller.signIn(SignInProvider.google);
      await controller.signIn(SignInProvider.github);
      expect(repository.providers, [SignInProvider.google]);
      expect(container.read(authActionProvider).busy, isTrue);
      repository.launch!.complete();
      await pending;
      expect(container.read(authActionProvider).waiting, isTrue);
      expect(container.read(authSessionProvider).asData!.value.account, isNull);
      await controller.signIn(SignInProvider.github);
      expect(repository.providers.length, 1);
      controller.retry();
      await controller.signIn(SignInProvider.github);
      expect(repository.providers.last, SignInProvider.github);
      repository.signedIn();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(authActionProvider).waiting, isFalse);
      expect(
        container.read(authSessionProvider).asData!.value.account?.id,
        'learner-1',
      );
    },
  );

  test(
    'Callback error during browser launch survives the launch completion',
    () async {
      repository.launch = Completer<void>();
      final controller = container.read(authActionProvider.notifier);
      final pending = controller.signIn(SignInProvider.google);
      repository.emit(const AuthSnapshot(message: 'Đăng nhập bị từ chối.'));
      await Future<void>.delayed(Duration.zero);
      repository.launch!.complete();
      await pending;
      expect(container.read(authActionProvider).waiting, isFalse);
      expect(
        container.read(authActionProvider).message,
        'Đăng nhập bị từ chối.',
      );
      await controller.signIn(SignInProvider.github);
      expect(container.read(authActionProvider).message, isNull);
      expect(container.read(authActionProvider).waiting, isTrue);
    },
  );

  test(
    'Launch failure allows retry; failed sign-out keeps the displayed account',
    () async {
      final controller = container.read(authActionProvider.notifier);
      repository.failure = const AuthFailure('Kiểm tra kết nối.');
      await controller.signIn(SignInProvider.github);
      expect(container.read(authActionProvider).message, 'Kiểm tra kết nối.');
      expect(container.read(authActionProvider).busy, isFalse);
      repository.failure = null;
      repository.signedIn();
      await Future<void>.delayed(Duration.zero);
      repository.failure = const AuthFailure('Chưa đăng xuất được.');
      expect(await controller.signOut(), isFalse);
      expect(
        container.read(authSessionProvider).asData!.value.account,
        isNotNull,
      );
      expect(
        container.read(authActionProvider).message,
        'Chưa đăng xuất được.',
      );
      repository.failure = null;
      expect(await controller.signOut(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(authSessionProvider).asData!.value.account, isNull);
    },
  );
}

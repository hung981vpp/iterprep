import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/auth/mobile_login_provider.dart';

import '../../../support/api_adapter.dart';
import '../../../support/fake_auth_repository.dart';

Future<void> flush() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  for (final scenario in ['success', 'unavailable', 'desktop']) {
    test('Mobile login reports only fresh native sign-in: $scenario', () async {
      debugDefaultTargetPlatformOverride = scenario == 'desktop'
          ? TargetPlatform.linux
          : TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final auth = FakeAuthRepository()..signedIn();
      final dispatched = Completer<void>();
      final adapter = ApiAdapter((r) {
        dispatched.complete();
        return jsonResponse(
          scenario == 'unavailable'
              ? {
                  'detail': {'code': 'database_unavailable'},
                }
              : {'last_mobile_login_at': '2026-12-24T06:00:00Z'},
          status: scenario == 'unavailable' ? 503 : 200,
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/v1/'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          apiClientProvider.overrideWith(
            (ref) => ApiClient(dio, auth, ref.watch(apiUserIdProvider)),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        dio.close(force: true);
        await auth.dispose();
      });
      // Match the app's watch: Riverpod pauses listeners with no subscribers.
      final tracking = container.listen(mobileLoginTrackingProvider, (_, _) {});
      addTearDown(tracking.close);
      await flush();
      expect(
        adapter.requests,
        isEmpty,
      ); // restored session is not a new sign-in
      auth.emit(AuthSnapshot(account: auth.current.account, isNewSignIn: true));
      if (scenario != 'desktop') {
        await dispatched.future.timeout(const Duration(seconds: 5));
      }
      await flush();
      expect(adapter.requests, hasLength(scenario == 'desktop' ? 0 : 1));
      if (scenario != 'desktop') {
        final request = adapter.requests.single;
        expect(request.uri.path, '/v1/me/mobile-login');
        expect(request.method, 'POST');
        expect(request.data, isEmpty);
        expect(request.headers['Authorization'], 'Bearer test-access-token');
      }
      auth.emit(
        AuthSnapshot(account: auth.current.account),
      ); // token refresh/restoration
      container.read(mobileLoginTrackingProvider); // app rebuild
      await flush();
      expect(adapter.requests, hasLength(scenario == 'desktop' ? 0 : 1));
      expect(
        auth.current.account?.id,
        'learner-1',
      ); // reporting failure never signs out
    });
  }
}

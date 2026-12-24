import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'auth_providers.dart';
import 'data/mobile_login_repository.dart';

final mobileLoginRepositoryProvider = Provider<MobileLoginRepository>(
  (ref) => MobileLoginRepository(ref.watch(apiClientProvider)),
);

/// Observe fresh native sign-ins only. Restore/refresh/rebuild is not a login.
final mobileLoginTrackingProvider = Provider<void>((ref) {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return;
  }
  ref.listen(authSessionProvider, (_, next) {
    final snapshot = next.asData?.value;
    if (snapshot?.isNewSignIn != true || snapshot?.account == null) return;
    // Reporting is optional: a missing migration/backend must not block sign-in.
    unawaited(
      ref.read(mobileLoginRepositoryProvider).record().catchError((
        Object error,
      ) {
        if (kDebugMode) {
          debugPrint('[mobile-login] not recorded (${error.runtimeType})');
        }
      }),
    );
  });
});

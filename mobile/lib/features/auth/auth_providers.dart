import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/unavailable_auth_repository.dart';
import 'domain/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => const UnavailableAuthRepository(),
);
final authSessionProvider = StreamProvider<AuthSnapshot>(
  (ref) => ref.watch(authRepositoryProvider).watch(),
);
final authAvailabilityProvider = Provider<String?>(
  (ref) => ref.watch(authRepositoryProvider).unavailableReason,
);

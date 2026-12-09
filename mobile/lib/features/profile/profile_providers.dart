import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences_provider.dart';
import 'data/local_appearance_repository.dart';
import 'domain/appearance_repository.dart';
import '../../core/network/api_client.dart';
import 'data/api_account_repository.dart';
import 'domain/account_profile.dart';

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => ApiAccountRepository(ref.watch(apiClientProvider)),
);
final accountProfileProvider = FutureProvider<AccountProfile?>((ref) {
  if (ref.watch(apiUserIdProvider) == null) return null;
  return ref.watch(accountRepositoryProvider).get();
}, retry: (retryCount, error) => null);

final appearanceRepositoryProvider = Provider<AppearanceRepository>(
  (ref) => LocalAppearanceRepository(ref.watch(preferencesProvider)),
);

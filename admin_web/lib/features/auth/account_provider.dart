import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/admin_api.dart';
import 'auth_providers.dart';
import 'domain/admin_account.dart';
import 'data/api_admin_account_repository.dart';

final adminAccountRepositoryProvider = Provider<AdminAccountRepository>(
  (ref) => ApiAdminAccountRepository(ref.watch(adminApiProvider)),
);

final adminAccountProvider = FutureProvider<AdminAccount?>((ref) async {
  if (ref.watch(adminUserIdProvider) == null) return null;
  return ref.watch(adminAccountRepositoryProvider).get();
}, retry: (count, error) => null);

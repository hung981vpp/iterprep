import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/admin_api.dart';
import '../auth/account_provider.dart';
import '../auth/auth_providers.dart';
import 'data/console_repository.dart';

final consoleRepositoryProvider = Provider<ConsoleRepository>(
  (ref) => ConsoleRepository(ref.watch(adminApiProvider)),
);
final consoleAllowedProvider = Provider.family<bool, String>((ref, section) {
  final a = ref.watch(adminAccountProvider).asData?.value;
  return a != null &&
      a.id == ref.watch(adminUserIdProvider) &&
      a.roles.contains(
        ['sources', 'reports', 'release'].contains(section)
            ? 'expert'
            : 'admin',
      );
});
typedef ConsoleQuery = ({
  String section,
  String? after,
  String? status,
  String? search,
});
final consolePageProvider = FutureProvider.autoDispose
    .family<ConsolePage, ConsoleQuery>((ref, q) {
      if (!ref.watch(consoleAllowedProvider(q.section))) {
        throw const ApiFailure(
          'Bạn không có quyền thực hiện chức năng này.',
          status: 403,
        );
      }
      return ref
          .watch(consoleRepositoryProvider)
          .page(q.section, after: q.after, status: q.status, search: q.search);
    }, retry: (n, e) => null);
final consoleOverviewProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) {
      if (!ref.watch(consoleAllowedProvider('overview'))) {
        throw const ApiFailure(
          'Chỉ Admin được xem dữ liệu vận hành.',
          status: 403,
        );
      }
      return ref.watch(consoleRepositoryProvider).observe('overview');
    }, retry: (n, e) => null);

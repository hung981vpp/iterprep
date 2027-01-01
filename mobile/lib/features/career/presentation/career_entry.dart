import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../career_providers.dart';

final careerEntryRouteProvider = FutureProvider<String>((ref) async {
  final goal = await ref.watch(goalRefreshProvider.future);
  return goal == null ? '/onboarding' : '/home';
}, retry: (count, error) => null);

/// A restored session checks the account's saved goal before choosing a page.
class CareerEntryScreen extends ConsumerWidget {
  const CareerEntryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(careerEntryRouteProvider);
    final userId = ref.watch(apiUserIdProvider);
    final destination = entry.asData?.value;
    final router = GoRouter.of(context);
    if (destination != null || userId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted &&
            ref.read(apiUserIdProvider) == userId &&
            router.routeInformationProvider.value.uri.path == '/start') {
          router.go(userId == null ? '/login' : destination!);
        }
      });
    }
    return CupertinoPageScaffold(
      backgroundColor: AppColors.resolve(context, AppColors.paper),
      navigationBar: AppNavigationBar(
        title: 'Mục tiêu học tập',
        textScaler: MediaQuery.textScalerOf(context),
      ),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: entry.hasError
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Chưa tải được mục tiêu của bạn.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.resolve(context, AppColors.ink),
                          ),
                        ),
                        const SizedBox(height: 16),
                        CupertinoButton(
                          onPressed: () => ref.invalidate(goalRefreshProvider),
                          child: const Text('Thử lại'),
                        ),
                        CupertinoButton(
                          onPressed: () => context.go('/onboarding'),
                          child: const Text('Thiết lập mục tiêu'),
                        ),
                        CupertinoButton(
                          onPressed: () => context.go('/home'),
                          child: const Text('Về trang chủ'),
                        ),
                      ],
                    )
                  : Semantics(
                      label: 'Đang tải mục tiêu của bạn',
                      child: const CupertinoActivityIndicator(),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

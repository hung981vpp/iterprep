import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/admin_api.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_theme_selector.dart';
import '../account_provider.dart';
import '../auth_providers.dart';
import '../domain/admin_auth.dart';

class AccessGate extends ConsumerWidget {
  const AccessGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(adminSessionProvider);
    final user = ref.watch(adminUserIdProvider);
    final action = ref.watch(authActionProvider);
    final block = ref.watch(accessBlockProvider);
    if (user == null) {
      return CupertinoPageScaffold(
        child: SafeArea(
          child: AdminPage(
            eyebrow: 'ITERPREP · XÁC THỰC QUẢN TRỊ',
            title: 'Không gian quản trị.',
            subtitle: 'Đăng nhập bằng tài khoản được cấp quyền quản trị hoặc chuyên gia.',
            children: [
              if (session.isLoading)
                const Text('Đang khôi phục phiên…')
              else
                Paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ref.watch(adminAuthProvider).unavailableReason
                          case final reason?)
                        FeedbackPanel(reason),
                      AdminButton(
                        'Đăng nhập với Google',
                        busy: action.busy,
                        onPressed:
                            ref.watch(adminAuthProvider).unavailableReason !=
                                null
                            ? null
                            : () => ref
                                  .read(authActionProvider.notifier)
                                  .signIn(LoginProvider.google),
                      ),
                      const SizedBox(height: 12),
                      AdminButton(
                        'Đăng nhập với GitHub',
                        secondary: true,
                        busy: action.busy,
                        onPressed:
                            ref.watch(adminAuthProvider).unavailableReason !=
                                null
                            ? null
                            : () => ref
                                  .read(authActionProvider.notifier)
                                  .signIn(LoginProvider.github),
                      ),
                      if (action.message case final message?) ...[
                        const SizedBox(height: 16),
                        Text(message),
                      ],
                      if (session.asData?.value.message
                          case final message?) ...[
                        const SizedBox(height: 16),
                        Text(message),
                      ],
                      const SizedBox(height: 8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: AdminThemeSelector(
                          key: ValueKey('admin-gate-theme-selector'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }
    final account = ref.watch(adminAccountProvider);
    final allowed =
        account.asData?.value?.id == user &&
        (account.asData?.value?.canManage ?? false);
    if (block != null || account.hasError || account.isLoading || !allowed) {
      return CupertinoPageScaffold(
        child: SafeArea(
          child: AdminPage(
            eyebrow: 'ITERPREP · KIỂM TRA QUYỀN',
            title: 'Kiểm tra quyền truy cập.',
            children: [
              FeedbackPanel(
                account.isLoading && block == null
                    ? 'Đang kiểm tra tài khoản…'
                    : block?.message ??
                          (account.hasError
                              ? errorMessage(account.error!)
                              : 'Tài khoản chưa được cấp quyền chuyên gia hoặc quản trị. Vui lòng liên hệ người quản lý hệ thống.'),
              ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  AdminButton(
                    'Kiểm tra lại quyền',
                    onPressed: () {
                      ref.read(accessBlockProvider.notifier).clear();
                      ref.invalidate(adminAccountProvider);
                    },
                  ),
                  AdminButton(
                    'Đăng xuất',
                    secondary: true,
                    busy: action.busy,
                    onPressed: () =>
                        ref.read(authActionProvider.notifier).signOut(),
                  ),
                  const AdminThemeSelector(
                    key: ValueKey('admin-gate-theme-selector'),
                  ),
                ],
              ),
              if (action.message case final message?) Text(message),
            ],
          ),
        ),
      );
    }
    return child;
  }
}

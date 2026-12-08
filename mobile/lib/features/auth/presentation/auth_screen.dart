import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import '../auth_providers.dart';
import '../domain/auth_repository.dart';
import 'auth_controller.dart';
import 'widgets/auth_social_button.dart';
import 'widgets/auth_welcome_layout.dart';

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authSessionProvider);
    final account = session.asData?.value.account;
    final action = ref.watch(authActionProvider);
    final unavailable = ref.watch(authAvailabilityProvider);
    final error = action.message;
    final enabled =
        unavailable == null &&
        !action.busy &&
        !action.waiting &&
        !session.isLoading;
    final controller = ref.read(authActionProvider.notifier);
    return AuthWelcomeLayout(
      title: account == null
          ? 'Chào mừng bạn đến với Trắc Nghiệm 247'
          : 'Chào mừng trở lại',
      subtitle: account == null
          ? 'Luyện trắc nghiệm thích ứng theo năng lực và chinh phục phỏng vấn IT cùng AI Agent.'
          : account.label,
      actions: [
        if (session.isLoading)
          const Center(child: CupertinoActivityIndicator()),
        if (account != null) ...[
          const Notice('Bạn đã đăng nhập thành công.'),
          const SizedBox(height: 24),
          ActionButton(
            'Về trang cá nhân',
            onPressed: () => context.go('/profile'),
          ),
        ] else ...[
          AuthSocialButton(
            provider: SignInProvider.google,
            onPressed: enabled
                ? () => controller.signIn(SignInProvider.google)
                : null,
          ),
          const SizedBox(height: 12),
          AuthSocialButton(
            provider: SignInProvider.github,
            onPressed: enabled
                ? () => controller.signIn(SignInProvider.github)
                : null,
          ),
          if (action.busy) ...[
            const SizedBox(height: 20),
            const Center(child: CupertinoActivityIndicator()),
          ],
          if (action.waiting) ...[
            const SizedBox(height: 24),
            const Notice(
              'Hoàn tất đăng nhập trong trình duyệt rồi quay lại ứng dụng. Nếu đã đóng trình duyệt, bạn có thể thử lại.',
            ),
            CupertinoButton(
              onPressed: controller.retry,
              child: const Text('Thử lại đăng nhập'),
            ),
          ],
          if (unavailable != null) ...[
            const SizedBox(height: 24),
            Notice(unavailable),
          ],
        ],
        if (error != null || session.hasError) ...[
          const SizedBox(height: 24),
          Semantics(
            liveRegion: true,
            child: Notice(
              error ?? 'Chưa tải được trạng thái đăng nhập. Vui lòng thử lại.',
            ),
          ),
        ],
      ],
    );
  }
}

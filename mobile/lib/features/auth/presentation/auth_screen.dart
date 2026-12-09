import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import '../auth_providers.dart';
import '../domain/auth_repository.dart';
import 'auth_controller.dart';
import 'widgets/auth_social_button.dart';
import 'widgets/auth_welcome_layout.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  Timer? _completionTimer;
  String? _completingAccountId;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authSessionProvider, (_, next) {
      final accountId = next.asData?.value.account?.id;
      if (accountId == _completingAccountId) return;
      _completionTimer?.cancel();
      _completingAccountId = accountId;
      if (accountId == null) return;
      _completionTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted &&
            ref.read(authSessionProvider).asData?.value.account?.id ==
                accountId) {
          context.go('/home');
        }
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _completionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authSessionProvider);
    final account = session.asData?.value.account;
    final action = ref.watch(authActionProvider);
    final unavailable = ref.watch(authAvailabilityProvider);
    final error = action.message;
    final enabled =
        account == null &&
        unavailable == null &&
        !action.busy &&
        !action.waiting &&
        !session.isLoading;
    final controller = ref.read(authActionProvider.notifier);
    return AuthWelcomeLayout(
      title: 'Chào mừng bạn đến với IterPrep',
      subtitle: 'Luyện trắc nghiệm thích ứng theo năng lực và chinh phục phỏng vấn IT cùng AI Agent.',
      actions: [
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
        if (session.isLoading || action.busy || account != null) ...[
          const SizedBox(height: 20),
          const Center(child: CupertinoActivityIndicator()),
        ],
        if (action.waiting && account == null) ...[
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
        if (account == null && (error != null || session.hasError)) ...[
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

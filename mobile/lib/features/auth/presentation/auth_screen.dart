import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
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
  String? _destinationError;
  bool _checkingGoal = false;
  int _routingVersion = 0;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authSessionProvider, (_, next) {
      final accountId = next.asData?.value.account?.id;
      if (accountId == _completingAccountId) return;
      _completionTimer?.cancel();
      _completingAccountId = accountId;
      _routingVersion++;
      _checkingGoal = false;
      _destinationError = null;
      if (accountId == null) return;
      _completionTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted &&
            ref.read(authSessionProvider).asData?.value.account?.id ==
                accountId) {
          _completeSignIn(accountId);
        }
      });
    }, fireImmediately: true);
  }

  Future<void> _completeSignIn(String accountId) async {
    if (_checkingGoal) return;
    final version = _routingVersion;
    setState(() {
      _checkingGoal = true;
      _destinationError = null;
    });
    try {
      final route = await ref.read(careerEntryRouteProvider.future);
      if (mounted &&
          version == _routingVersion &&
          ref.read(authSessionProvider).asData?.value.account?.id ==
              accountId) {
        context.go(route);
      }
    } catch (_) {
      if (mounted && version == _routingVersion) {
        setState(() {
          _checkingGoal = false;
          _destinationError =
              'Chưa tải được mục tiêu của bạn. Bạn thử lại nhé.';
        });
      }
    }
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
        if (session.isLoading ||
            action.busy ||
            account != null && _destinationError == null) ...[
          const SizedBox(height: 20),
          const Center(child: CupertinoActivityIndicator()),
        ],
        if (account != null && _destinationError != null) ...[
          const SizedBox(height: 20),
          Notice(_destinationError!),
          CupertinoButton(
            onPressed: () {
              ref.invalidate(goalRefreshProvider);
              _completeSignIn(account.id);
            },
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

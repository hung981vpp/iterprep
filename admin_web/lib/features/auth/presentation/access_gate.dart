import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/network/admin_api.dart';
import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_theme_selector.dart';
import '../../../shared/widgets/admin_logo.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../account_provider.dart';
import '../auth_providers.dart';
import '../domain/admin_auth.dart';

class AccessGate extends ConsumerWidget {
  const AccessGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void notify(String? message) {
      if (message == null) return;
      KiteToast.show(
        context,
        title: 'Chưa hoàn tất thao tác',
        description: message,
        tone: KiteTone.danger,
      );
    }

    ref.listen(
      authActionProvider.select((state) => state.message),
      (_, message) => notify(message),
    );
    ref.listen(
      adminSessionProvider.select((session) => session.asData?.value.message),
      (_, message) => notify(message),
    );
    ref.listen(adminUserIdProvider, (previous, next) {
      if (previous != next) ShadToaster.maybeOf(context)?.hide(animate: false);
    });
    final session = ref.watch(adminSessionProvider);
    final user = ref.watch(adminUserIdProvider);
    final action = ref.watch(authActionProvider);
    final block = ref.watch(accessBlockProvider);
    if (user == null) {
      final unavailable = ref.watch(adminAuthProvider).unavailableReason;
      final sessionMessage = session.asData?.value.message;
      return _AuthScaffold(
        title: 'Đăng nhập',
        centerHeading: true,
        subtitle: 'Sử dụng tài khoản được cấp quyền để tiếp tục.',
        footer: 'Chỉ dành cho quản trị viên và chuyên gia nội dung.',
        child: session.isLoading
            ? const AdminSkeleton.compact(label: 'Đang khôi phục phiên…')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (unavailable != null)
                    FeedbackPanel(unavailable, tone: AdminNoticeTone.warning),
                  AdminButton(
                    'Đăng nhập với Google',
                    secondary: true,
                    expand: true,
                    busy: action.busy,
                    leading: SvgPicture.string(
                      _googleMarkSvg,
                      width: 20,
                      height: 20,
                      excludeFromSemantics: true,
                    ),
                    onPressed: unavailable != null
                        ? null
                        : () => ref
                              .read(authActionProvider.notifier)
                              .signIn(LoginProvider.google),
                  ),
                  if (action.waitingForProvider && sessionMessage == null) ...[
                    const SizedBox(height: AdminSpacing.lg),
                    Semantics(
                      liveRegion: true,
                      label: 'Đang chờ đăng nhập…',
                      child: const Center(
                        key: ValueKey('admin-sign-in-waiting'),
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      );
    }

    final account = ref.watch(adminAccountProvider);
    final allowed =
        account.asData?.value?.id == user &&
        (account.asData?.value?.canManage ?? false);
    if (account.isLoading && block == null) {
      return const _AccessCheckLoading();
    }
    if (block != null || account.hasError || account.isLoading || !allowed) {
      final noticeTone = block != null || account.hasError
          ? AdminNoticeTone.error
          : AdminNoticeTone.warning;
      final noticeMessage =
          block?.message ??
          (account.hasError
              ? errorMessage(account.error!)
              : 'Tài khoản chưa được cấp quyền chuyên gia hoặc quản trị. Vui lòng liên hệ người quản lý hệ thống.');
      return _AuthScaffold(
        maxWidth: 480,
        title: 'Kiểm tra quyền truy cập.',
        subtitle: 'Máy chủ xác minh vai trò quản trị viên hoặc chuyên gia nội dung trước khi mở dữ liệu.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FeedbackPanel(noticeMessage, tone: noticeTone),
            Wrap(
              spacing: AdminSpacing.md,
              runSpacing: AdminSpacing.md,
              children: [
                AdminButton(
                  'Kiểm tra lại quyền',
                  leading: const Icon(LucideIcons.refreshCw, size: 15),
                  onPressed: () {
                    ref.read(accessBlockProvider.notifier).clear();
                    ref.invalidate(adminAccountProvider);
                  },
                ),
                AdminButton(
                  'Đăng xuất',
                  secondary: true,
                  busy: action.busy,
                  leading: const Icon(LucideIcons.logOut, size: 15),
                  onPressed: () =>
                      ref.read(authActionProvider.notifier).signOut(),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return child;
  }
}

class _AccessCheckLoading extends StatelessWidget {
  const _AccessCheckLoading();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: KiteColors.of(context).background,
    body: SafeArea(
      child: Center(
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(height: KiteSpace.md),
              Text('Đang kiểm tra quyền…', style: KiteText.of(context).muted),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({
    required this.title,
    required this.child,
    this.subtitle,
    this.footer,
    this.maxWidth = 400,
    this.centerHeading = false,
  });
  final String title;
  final String? subtitle, footer;
  final Widget child;
  final double maxWidth;
  final bool centerHeading;

  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KiteSpace.xl,
                    vertical: 80,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - 160).clamp(
                        0,
                        double.infinity,
                      ),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxWidth),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const AdminLogo(size: 40),
                                const SizedBox(width: KiteSpace.sm),
                                Flexible(
                                  child: Text(
                                    'IterPrep',
                                    style: t.h3.copyWith(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -.8,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: KiteSpace.xxl),
                            KiteCard(
                              padding: const EdgeInsets.all(KiteSpace.xl),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      title,
                                      textAlign: centerHeading
                                          ? TextAlign.center
                                          : TextAlign.start,
                                      style: centerHeading
                                          ? t.large.copyWith(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w600,
                                            )
                                          : t.h3,
                                    ),
                                  ),
                                  if (subtitle != null) ...[
                                    const SizedBox(height: KiteSpace.sm),
                                    Text(
                                      subtitle!,
                                      textAlign: centerHeading
                                          ? TextAlign.center
                                          : TextAlign.start,
                                      style: t.muted.copyWith(height: 1.6),
                                    ),
                                  ],
                                  const SizedBox(height: KiteSpace.xl),
                                  child,
                                ],
                              ),
                            ),
                            if (footer != null) ...[
                              const SizedBox(height: KiteSpace.xl),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: ExcludeSemantics(
                                      child: Icon(
                                        Icons.lock_outline,
                                        size: 14,
                                        color: c.mutedForeground,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: KiteSpace.sm),
                                  Flexible(
                                    child: Text(
                                      footer!,
                                      textAlign: TextAlign.center,
                                      style: t.small.copyWith(
                                        color: c.mutedForeground,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Positioned(
              top: KiteSpace.md,
              right: KiteSpace.md,
              child: AdminThemeSelector(
                key: ValueKey('admin-gate-theme-selector'),
                compact: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Google Identity sign-in HTML configurator code sample (Apache-2.0).
// Source: https://developers.google.com/identity/branding-guidelines
// Original SVG paths/colors retained. Bundled inline; no runtime image request.
const _googleMarkSvg = r'''
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">
        <path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"></path>
        <path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"></path>
        <path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"></path>
        <path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"></path>
        <path fill="none" d="M0 0h48v48H0z"></path>
      </svg>
''';

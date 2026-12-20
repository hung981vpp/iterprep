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
    final session = ref.watch(adminSessionProvider);
    final user = ref.watch(adminUserIdProvider);
    final action = ref.watch(authActionProvider);
    final block = ref.watch(accessBlockProvider);
    if (user == null) {
      final unavailable = ref.watch(adminAuthProvider).unavailableReason;
      final sessionMessage = session.asData?.value.message;
      return _AuthScaffold(
        title: 'Đăng nhập',
        subtitle: 'Sử dụng tài khoản Google được cấp quyền để tiếp tục.',
        footer: 'Chỉ dành cho Admin và Chuyên gia nội dung.',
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
                    leading: _GoogleMark(
                      color: AdminColors.resolve(
                        context,
                        unavailable != null
                            ? AdminColors.disabledInk
                            : AdminColors.headingInk,
                      ),
                    ),
                    onPressed: unavailable != null
                        ? null
                        : () => ref
                              .read(authActionProvider.notifier)
                              .signIn(LoginProvider.google),
                  ),
                  if (action.message case final message?) ...[
                    const SizedBox(height: AdminSpacing.lg),
                    FeedbackPanel(message, tone: AdminNoticeTone.error),
                  ],
                  if (sessionMessage != null) ...[
                    const SizedBox(height: AdminSpacing.lg),
                    FeedbackPanel(sessionMessage, tone: AdminNoticeTone.info),
                  ],
                ],
              ),
      );
    }

    final account = ref.watch(adminAccountProvider);
    final allowed =
        account.asData?.value?.id == user &&
        (account.asData?.value?.canManage ?? false);
    if (block != null || account.hasError || account.isLoading || !allowed) {
      final checking = account.isLoading && block == null;
      final noticeTone = checking
          ? AdminNoticeTone.info
          : block != null || account.hasError
          ? AdminNoticeTone.error
          : AdminNoticeTone.warning;
      final noticeMessage = checking
          ? 'Đang kiểm tra tài khoản…'
          : block?.message ??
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
            if (checking)
              const Padding(
                padding: EdgeInsets.only(bottom: AdminSpacing.lg),
                child: AdminSkeleton.compact(label: 'Đang kiểm tra tài khoản…'),
              )
            else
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
            if (action.message case final message?) ...[
              const SizedBox(height: AdminSpacing.md),
              Text(message, style: AdminTypography.caption(context)),
            ],
          ],
        ),
      );
    }
    return child;
  }
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({
    required this.title,
    required this.child,
    this.subtitle,
    this.footer,
    this.maxWidth = 400,
  });
  final String title;
  final String? subtitle, footer;
  final Widget child;
  final double maxWidth;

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
                                const AdminLogo(size: 32),
                                const SizedBox(width: KiteSpace.sm),
                                Flexible(child: Text('IterPrep', style: t.h4)),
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
                                    child: Text(title, style: t.h3),
                                  ),
                                  if (subtitle != null) ...[
                                    const SizedBox(height: KiteSpace.sm),
                                    Text(
                                      subtitle!,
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

/// Crisp monochrome geometric "G" mark (no external image asset needed).
class _GoogleMark extends StatelessWidget {
  const _GoogleMark({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 16,
    child: CustomPaint(painter: _GoogleMarkPainter(color)),
  );
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: size.width * 0.42,
    );
    canvas.drawArc(rect, -0.55, 5.15, false, stroke);
    final midY = size.height / 2;
    canvas.drawLine(
      Offset(size.width * 0.52, midY),
      Offset(size.width * 0.91, midY),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_GoogleMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

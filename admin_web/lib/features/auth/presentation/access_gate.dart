import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/network/admin_api.dart';
import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_theme_selector.dart';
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
        eyebrow: 'ITERPREP · XÁC THỰC QUẢN TRỊ',
        title: 'Không gian quản trị.',
        subtitle:
            'Đăng nhập bằng tài khoản được cấp quyền quản trị hoặc chuyên gia.',
        footer: 'Quyền truy cập được xác thực từ máy chủ · Dành cho quản trị viên và chuyên gia nội dung.',
        child: session.isLoading
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: AdminSpacing.lg),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AdminColors.resolve(
                          context,
                          AdminColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AdminSpacing.md),
                    Flexible(
                      child: Text(
                        'Đang khôi phục phiên…',
                        style: AdminTypography.body(context),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (unavailable != null)
                    FeedbackPanel(unavailable, tone: AdminNoticeTone.warning),
                  AdminButton(
                    'Đăng nhập với Google',
                    expand: true,
                    busy: action.busy,
                    leading: _GoogleMark(
                      color: AdminColors.resolve(
                        context,
                        unavailable != null
                            ? AdminColors.disabledInk
                            : AdminColors.onInteractivePrimary,
                      ),
                    ),
                    onPressed: unavailable != null
                        ? null
                        : () => ref
                              .read(authActionProvider.notifier)
                              .signIn(LoginProvider.google),
                  ),
                  const SizedBox(height: AdminSpacing.md),
                  AdminButton(
                    'Đăng nhập với GitHub',
                    secondary: true,
                    expand: true,
                    busy: action.busy,
                    leading: Icon(
                      LucideIcons.gitBranch,
                      size: 16,
                      color: AdminColors.resolve(
                        context,
                        unavailable != null
                            ? AdminColors.disabledInk
                            : AdminColors.onInteractiveSecondary,
                      ),
                    ),
                    onPressed: unavailable != null
                        ? null
                        : () => ref
                              .read(authActionProvider.notifier)
                              .signIn(LoginProvider.github),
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
        eyebrow: 'ITERPREP · KIỂM TRA QUYỀN',
        title: 'Kiểm tra quyền truy cập.',
        subtitle: 'Máy chủ xác minh vai trò quản trị viên hoặc chuyên gia nội dung trước khi mở dữ liệu.',
        icon: LucideIcons.shieldCheck,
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
    required this.eyebrow,
    required this.title,
    required this.child,
    this.subtitle,
    this.footer,
    this.icon,
    this.maxWidth = 440,
  });
  final String eyebrow, title;
  final String? subtitle, footer;
  final IconData? icon;
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(KiteSpace.md),
              child: Align(
                alignment: Alignment.topRight,
                child: AdminThemeSelector(
                  key: ValueKey('admin-gate-theme-selector'),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(KiteSpace.xl),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              icon ?? Icons.change_history,
                              size: 22,
                              color: c.primary,
                            ),
                            const SizedBox(width: KiteSpace.sm),
                            Flexible(child: Text('IterPrep', style: t.h4)),
                          ],
                        ),
                        const SizedBox(height: KiteSpace.xxl),
                        KiteCard(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(eyebrow, style: t.muted),
                              const SizedBox(height: KiteSpace.sm),
                              Semantics(
                                header: true,
                                child: Text(title, style: t.h3),
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: KiteSpace.xs),
                                Text(subtitle!, style: t.muted),
                              ],
                              const SizedBox(height: KiteSpace.xl),
                              child,
                            ],
                          ),
                        ),
                        if (footer != null) ...[
                          const SizedBox(height: KiteSpace.xl),
                          Text(
                            footer!,
                            textAlign: TextAlign.center,
                            style: t.small.copyWith(color: c.mutedForeground),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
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

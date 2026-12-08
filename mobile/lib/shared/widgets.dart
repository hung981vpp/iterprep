import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';

class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.subtitle,
    this.back = false,
  });
  final String title;
  final String? eyebrow, subtitle;
  final List<Widget> children;
  final bool back;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    child: SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (back)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: CupertinoButton(
                            padding: const EdgeInsets.only(right: 16),
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go('/home'),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.chevron_left, size: 18),
                                SizedBox(width: 4),
                                Text('Quay lại'),
                              ],
                            ),
                          ),
                        ),
                      const PreviewLabel(),
                      const SizedBox(height: 28),
                      if (eyebrow != null) ...[
                        Kicker(eyebrow!),
                        const SizedBox(height: 8),
                      ],
                      Semantics(
                        header: true,
                        child: Text(title, style: heading(32)),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 12),
                        MutedText(subtitle!),
                      ],
                      const SizedBox(height: 28),
                      ...children,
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

class PreviewLabel extends StatelessWidget {
  const PreviewLabel({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        CupertinoIcons.circle_lefthalf_fill,
        size: 18,
        color: AppColors.resolve(context, AppColors.primary),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'TRẮC NGHIỆM 247',
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 1.5,
            fontWeight: FontWeight.w700,
            color: AppColors.resolve(context, AppColors.primary),
          ),
        ),
      ),
      const Text('BẢN MẪU', style: TextStyle(fontSize: 10, letterSpacing: 1)),
    ],
  );
}

class Kicker extends StatelessWidget {
  const Kicker(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: 11,
      letterSpacing: 1.5,
      fontWeight: FontWeight.w600,
      color: AppColors.resolve(context, color ?? AppColors.muted),
    ),
  );
}

class MutedText extends StatelessWidget {
  const MutedText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: AppColors.resolve(context, AppColors.muted),
      height: 1.6,
    ),
  );
}

class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.color,
    this.padding = 20,
  });
  final Widget child;
  final Color? color;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: AppColors.resolve(context, color ?? AppColors.surface),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.resolve(context, AppColors.line)),
    ),
    child: child,
  );
}

class ActionButton extends StatelessWidget {
  const ActionButton(
    this.label, {
    super.key,
    this.onPressed,
    this.secondary = false,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool secondary, busy;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: CupertinoButton(
      color: AppColors.resolve(
        context,
        secondary ? AppColors.tint : AppColors.primary,
      ),
      disabledColor: AppColors.resolve(context, AppColors.line),
      borderRadius: BorderRadius.circular(12),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const CupertinoActivityIndicator()
          : Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.resolve(
                  context,
                  secondary ? AppColors.ink : AppColors.onPrimary,
                ),
              ),
            ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 14),
    child: Semantics(header: true, child: Text(title, style: heading(21))),
  );
}

class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: onTap,
    child: PaperCard(
      child: Row(
        children: [
          Icon(icon, color: AppColors.resolve(context, AppColors.primary)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.resolve(context, AppColors.ink),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.resolve(context, AppColors.muted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(CupertinoIcons.chevron_right, size: 16),
        ],
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(
    this.message, {
    super.key,
    this.icon = CupertinoIcons.info_circle,
  });
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => PaperCard(
    color: AppColors.tint,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 20,
          color: AppColors.resolve(context, AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );
}

Future<void> showMessage(BuildContext context, String title, String message) =>
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );

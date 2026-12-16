import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/network/admin_api.dart';
import '../../core/theme/admin_theme.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
    this.eyebrow = 'ITERPREP · QUẢN TRỊ',
  });
  final String title, eyebrow;
  final String? subtitle;
  final List<Widget> children, actions;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 20 : 40),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(eyebrow, style: AdminTypography.kicker(context)),
            const SizedBox(height: AdminSpacing.md),
            Semantics(
              header: true,
              child: Text(title, style: AdminTypography.display(context)),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: AdminSpacing.md),
              Text(
                subtitle!,
                style: AdminTypography.caption(context)
                    .copyWith(fontSize: 14.5, height: 1.6),
              ),
            ],
            const SizedBox(height: AdminSpacing.xl),
            Container(
              height: 1,
              color: AdminColors.resolve(context, AdminColors.line),
            ),
            const SizedBox(height: AdminSpacing.xl),
            if (actions.isNotEmpty) ...[
              Wrap(spacing: 12, runSpacing: 12, children: actions),
              const SizedBox(height: AdminSpacing.xxl),
            ],
            ...children,
          ],
        ),
      ),
    ),
  );
}

class Paper extends StatelessWidget {
  const Paper({super.key, required this.child, this.borderColor});
  final Widget child;
  final Color? borderColor;
  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: AdminSpacing.lg),
      padding: const EdgeInsets.all(AdminSpacing.xl),
      decoration: BoxDecoration(
        color: AdminColors.resolve(context, AdminColors.paper),
        border: Border.all(
          color: AdminColors.resolve(context, borderColor ?? AdminColors.line),
        ),
        borderRadius: BorderRadius.circular(AdminRadius.card),
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0A182338),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: child,
    );
  }
}

class AdminButton extends StatelessWidget {
  const AdminButton(
    this.label, {
    super.key,
    this.onPressed,
    this.busy = false,
    this.secondary = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool busy, secondary;
  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null && !busy;
    final fill = AdminColors.resolve(
      context,
      disabled
          ? AdminColors.disabledFill
          : secondary
          ? AdminColors.interactiveSecondary
          : AdminColors.interactivePrimary,
    );
    final foreground = AdminColors.resolve(
      context,
      disabled
          ? AdminColors.disabledInk
          : secondary
          ? AdminColors.onInteractiveSecondary
          : AdminColors.onInteractivePrimary,
    );
    final border = AdminColors.resolve(
      context,
      disabled
          ? AdminColors.disabledBorder
          : AdminColors.interactiveSecondaryBorder,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AdminRadius.input),
        border: secondary || disabled ? Border.all(color: border) : null,
      ),
      child: CupertinoButton(
        onPressed: busy ? null : onPressed,
        color: fill,
        disabledColor: fill,
        borderRadius: BorderRadius.circular(AdminRadius.input),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: busy
            ? CupertinoActivityIndicator(color: foreground)
            : Text(
                label,
                textAlign: TextAlign.center,
                style: AdminTypography.button(foreground),
              ),
      ),
    );
  }
}

class LabeledField extends StatelessWidget {
  const LabeledField(
    this.label, {
    super.key,
    required this.controller,
    this.enabled = true,
    this.maxLines = 1,
    this.maxLength,
    this.placeholder,
    this.onChanged,
  });
  final String label;
  final TextEditingController controller;
  final bool enabled;
  final int maxLines;
  final int? maxLength;
  final String? placeholder;
  final ValueChanged<String>? onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AdminSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AdminTypography.bodyStrong(context)),
        const SizedBox(height: AdminSpacing.sm),
        Semantics(
          label: label,
          child: CupertinoTextField(
            controller: controller,
            enabled: enabled,
            maxLines: maxLines,
            maxLength: maxLength,
            placeholder: placeholder,
            onChanged: onChanged,
            padding: const EdgeInsets.all(14),
            decoration: adminFieldDecoration(context, enabled: enabled),
            style: AdminTypography.body(context).copyWith(
              color: AdminColors.resolve(
                context,
                enabled ? AdminColors.ink : AdminColors.disabledInk,
              ),
            ),
            placeholderStyle: AdminTypography.body(context).copyWith(
              color: AdminColors.resolve(context, AdminColors.disabledInk),
            ),
          ),
        ),
      ],
    ),
  );
}

enum AdminNoticeTone { info, success, warning, error }

class FeedbackPanel extends StatelessWidget {
  const FeedbackPanel(
    this.message, {
    super.key,
    this.onRetry,
    this.tone = AdminNoticeTone.info,
  });
  final String message;
  final VoidCallback? onRetry;
  final AdminNoticeTone tone;
  @override
  Widget build(BuildContext context) {
    final (fill, border, accent, icon) = switch (tone) {
      AdminNoticeTone.info => (
        AdminColors.paper,
        AdminColors.line,
        AdminColors.kickerInk,
        CupertinoIcons.info_circle,
      ),
      AdminNoticeTone.success => (
        AdminColors.successSurface,
        AdminColors.successBorder,
        AdminColors.success,
        CupertinoIcons.checkmark_circle,
      ),
      AdminNoticeTone.warning => (
        AdminColors.warningSurface,
        AdminColors.warningBorder,
        AdminColors.warning,
        CupertinoIcons.exclamationmark_triangle,
      ),
      AdminNoticeTone.error => (
        AdminColors.errorSurface,
        AdminColors.errorBorder,
        AdminColors.error,
        CupertinoIcons.exclamationmark_circle,
      ),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: AdminSpacing.lg),
      padding: const EdgeInsets.all(AdminSpacing.xl),
      decoration: BoxDecoration(
        color: AdminColors.resolve(context, fill),
        border: Border.all(color: AdminColors.resolve(context, border)),
        borderRadius: BorderRadius.circular(AdminRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: AdminColors.resolve(context, accent)),
              const SizedBox(width: AdminSpacing.md),
              Expanded(
                child: Text(message, style: AdminTypography.body(context)),
              ),
            ],
          ),
          if (onRetry != null) ...[
            const SizedBox(height: AdminSpacing.lg),
            AdminButton('Thử lại', onPressed: onRetry),
          ],
        ],
      ),
    );
  }
}

enum AdminStatusTone { neutral, accent, info, success, warning, error }

/// Status pill. The label is rendered exactly as supplied.
class AdminStatusBadge extends StatelessWidget {
  const AdminStatusBadge(
    this.label, {
    super.key,
    this.tone = AdminStatusTone.neutral,
  });
  final String label;
  final AdminStatusTone tone;
  @override
  Widget build(BuildContext context) {
    final (fill, border, foreground) = switch (tone) {
      AdminStatusTone.neutral => (
        AdminColors.tint,
        AdminColors.line,
        AdminColors.muted,
      ),
      AdminStatusTone.accent => (
        AdminColors.tint,
        AdminColors.choiceSelectedBorder,
        AdminColors.kickerInk,
      ),
      AdminStatusTone.info => (
        AdminColors.infoSurface,
        AdminColors.infoBorder,
        AdminColors.info,
      ),
      AdminStatusTone.success => (
        AdminColors.successSurface,
        AdminColors.successBorder,
        AdminColors.success,
      ),
      AdminStatusTone.warning => (
        AdminColors.warningSurface,
        AdminColors.warningBorder,
        AdminColors.warning,
      ),
      AdminStatusTone.error => (
        AdminColors.errorSurface,
        AdminColors.errorBorder,
        AdminColors.error,
      ),
    };
    final color = AdminColors.resolve(context, foreground);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AdminColors.resolve(context, fill),
        borderRadius: BorderRadius.circular(AdminRadius.pill),
        border: Border.all(color: AdminColors.resolve(context, border)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: AdminTypography.family,
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminCodeBlock extends StatelessWidget {
  const AdminCodeBlock(this.code, {super.key});
  final String code;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AdminColors.resolve(context, AdminColors.codeSurface),
      borderRadius: BorderRadius.circular(AdminRadius.input),
      border: Border.all(color: AdminColors.resolve(context, AdminColors.line)),
    ),
    child: Text(code, style: AdminTypography.code(context)),
  );
}

class AdminChoiceCard extends StatelessWidget {
  const AdminChoiceCard({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fill = AdminColors.resolve(
      context,
      !enabled
          ? AdminColors.disabledFill
          : selected
          ? AdminColors.choiceSelectedFill
          : AdminColors.paper,
    );
    final border = AdminColors.resolve(
      context,
      !enabled
          ? AdminColors.disabledBorder
          : selected
          ? AdminColors.choiceSelectedBorder
          : AdminColors.line,
    );
    final ink = AdminColors.resolve(
      context,
      enabled ? AdminColors.ink : AdminColors.disabledInk,
    );
    return Semantics(
      selected: selected,
      button: true,
      enabled: enabled,
      child: AnimatedContainer(
        duration: AdminMotion.resolve(context),
        curve: AdminMotion.curve,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(AdminRadius.control),
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: CupertinoButton(
          padding: const EdgeInsets.all(AdminSpacing.lg),
          alignment: Alignment.centerLeft,
          onPressed: onTap,
          child: Row(
            children: [
              Icon(
                selected
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
                size: 22,
                color: selected && enabled ? border : ink,
              ),
              const SizedBox(width: AdminSpacing.md),
              Expanded(
                child: Text(
                  label,
                  style: AdminTypography.body(context).copyWith(color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String errorMessage(Object error) => error is ApiFailure
    ? error.message
    : 'Chưa tải được dữ liệu. Vui lòng thử lại.';

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message,
) async =>
    await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> chooseValue(
  BuildContext context,
  String title,
  Map<String, String> choices,
) => showCupertinoModalPopup<String>(
  context: context,
  builder: (context) => CupertinoActionSheet(
    title: Text(title),
    actions: [
      for (final entry in choices.entries)
        CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context, entry.key),
          child: Text(entry.value),
        ),
    ],
    cancelButton: CupertinoActionSheetAction(
      onPressed: () => Navigator.pop(context),
      child: const Text('Hủy'),
    ),
  ),
);

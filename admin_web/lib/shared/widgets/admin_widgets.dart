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
  });
  final String title;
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
            const Text(
              'IterPrep · NỘI DUNG',
              style: TextStyle(
                color: AdminColors.primary,
                fontSize: 12,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 32,
                  height: 1.3,
                ),
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 12),
              Text(subtitle!, style: const TextStyle(color: AdminColors.muted)),
            ],
            const SizedBox(height: 24),
            if (actions.isNotEmpty) ...[
              Wrap(spacing: 12, runSpacing: 12, children: actions),
              const SizedBox(height: 24),
            ],
            ...children,
          ],
        ),
      ),
    ),
  );
}

class Paper extends StatelessWidget {
  const Paper({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: CupertinoDynamicColor.resolve(AdminColors.paper, context),
      border: Border.all(
        color: CupertinoDynamicColor.resolve(AdminColors.line, context),
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );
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
  Widget build(BuildContext context) => CupertinoButton(
    onPressed: busy ? null : onPressed,
    color: secondary ? AdminColors.paper : AdminColors.primary,
    disabledColor: AdminColors.line,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    child: busy
        ? const CupertinoActivityIndicator()
        : Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: secondary ? AdminColors.primary : AdminColors.paper,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
  );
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
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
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
          ),
        ),
      ],
    ),
  );
}

class FeedbackPanel extends StatelessWidget {
  const FeedbackPanel(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Paper(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message),
        if (onRetry != null) ...[
          const SizedBox(height: 16),
          AdminButton('Thử lại', onPressed: onRetry),
        ],
      ],
    ),
  );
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

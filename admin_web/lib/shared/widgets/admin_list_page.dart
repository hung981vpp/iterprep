import 'dart:async';

import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';

import '../../core/theme/admin_theme.dart';

import 'package:material_ui/material_ui.dart';

/// Compact viewports keep the existing scrollable card layout.
bool useAdminListTable(BuildContext context) =>
    KiteBreak.isDesktop(context) &&
    MediaQuery.sizeOf(context).height >= 700 &&
    MediaQuery.textScalerOf(context).scale(14) <= 21;

/// Kite resource-list layout: toolbar, a bounded grid, and an optional footer.
class AdminListPage extends StatelessWidget {
  const AdminListPage({
    super.key,
    required this.toolbar,
    required this.child,
    this.footer,
    this.description,
    this.helpTitle = 'Hướng dẫn sử dụng',
    this.helpSteps = const [],
    this.helpNotes = const [],
    this.header = const [],
  });

  final List<Widget> toolbar, header;
  final Widget child;
  final Widget? footer;
  final String? description;
  final String helpTitle;
  final List<String> helpSteps, helpNotes;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(KiteSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in header) ...[
          item,
          const SizedBox(height: KiteSpace.md),
        ],
        Wrap(
          spacing: KiteSpace.md,
          runSpacing: KiteSpace.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...toolbar,
            if (description != null)
              _AdminPageHelp(
                key: ValueKey((helpTitle, description)),
                title: helpTitle,
                summary: description!,
                steps: helpSteps,
                notes: helpNotes,
              ),
          ],
        ),
        const SizedBox(height: KiteSpace.lg),
        Expanded(child: child),
        if (footer != null) ...[const SizedBox(height: KiteSpace.md), footer!],
      ],
    ),
  );
}

class _AdminPageHelp extends StatefulWidget {
  const _AdminPageHelp({
    super.key,
    required this.title,
    required this.summary,
    required this.steps,
    required this.notes,
  });
  final String title, summary;
  final List<String> steps, notes;
  @override
  State<_AdminPageHelp> createState() => _AdminPageHelpState();
}

class _AdminPageHelpState extends State<_AdminPageHelp> {
  final controller = ShadPopoverController();
  Timer? _hideTimer;

  void _show() {
    _hideTimer?.cancel();
    controller.show();
  }

  void _hideAfterExit() {
    _hideTimer?.cancel();
    // Allow crossing the small gap from the icon into the scrollable help.
    _hideTimer = Timer(const Duration(milliseconds: 250), controller.hide);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final reduced = AdminMotion.resolve(context) == Duration.zero;
    return ShadPopover(
      controller: controller,
      padding: EdgeInsets.zero,
      effects: reduced ? const [] : null,
      reverseDuration: reduced ? Duration.zero : null,
      popover: (context) {
        final t = KiteText.of(context);
        return MouseRegion(
          onEnter: (_) => _show(),
          onExit: (_) => _hideAfterExit(),
          child: DefaultTextStyle.merge(
            textAlign: TextAlign.start,
            child: SizedBox(
              key: const ValueKey('admin-page-help-panel'),
              width: (size.width - 32).clamp(1.0, 440.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (size.height * .75).clamp(64.0, 600.0),
                ),
                child: SingleChildScrollView(
                  primary: false,
                  child: Padding(
                    padding: const EdgeInsets.all(KiteSpace.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(widget.title, style: t.large),
                              ),
                            ),
                            const SizedBox(width: KiteSpace.sm),
                            Semantics(
                              label: 'Đóng hướng dẫn',
                              child: ShadIconButton.ghost(
                                key: const ValueKey('admin-page-help-close'),
                                width: 28,
                                height: 28,
                                padding: EdgeInsets.zero,
                                icon: const Icon(LucideIcons.x, size: 16),
                                onPressed: controller.hide,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: KiteSpace.sm),
                        Text(
                          widget.summary,
                          style: t.muted.copyWith(fontSize: 13, height: 1.6),
                        ),
                        if (widget.steps.isNotEmpty) ...[
                          const SizedBox(height: KiteSpace.xl),
                          Text('Cách sử dụng', style: t.small),
                          const SizedBox(height: KiteSpace.md),
                          for (var i = 0; i < widget.steps.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: KiteSpace.md,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: Text('${i + 1}.', style: t.muted),
                                  ),
                                  Expanded(
                                    child: Text(
                                      widget.steps[i],
                                      style: t.p.copyWith(
                                        fontSize: 13,
                                        height: 1.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        if (widget.notes.isNotEmpty) ...[
                          const SizedBox(height: KiteSpace.md),
                          Text('Bạn cần biết', style: t.small),
                          const SizedBox(height: KiteSpace.md),
                          for (final note in widget.notes)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: KiteSpace.sm,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('•  ', style: t.muted),
                                  Expanded(
                                    child: Text(
                                      note,
                                      style: t.muted.copyWith(
                                        fontSize: 13,
                                        height: 1.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: MouseRegion(
        onEnter: (_) => _show(),
        onExit: (_) => _hideAfterExit(),
        child: Semantics(
          label: 'Hướng dẫn sử dụng',
          child: ShadIconButton.ghost(
            key: const ValueKey('admin-page-help-trigger'),
            width: 32,
            height: 32,
            padding: EdgeInsets.zero,
            onPressed: _show,
            icon: Icon(
              Icons.help_outline,
              size: 18,
              color: KiteColors.of(context).mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

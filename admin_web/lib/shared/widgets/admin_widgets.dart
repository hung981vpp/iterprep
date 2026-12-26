import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:flutter/services.dart';

import '../../core/network/admin_api.dart';
import '../../core/theme/admin_theme.dart';
import 'admin_error_state.dart';
import 'admin_scroll_view.dart';

export 'admin_skeleton.dart';
export 'admin_form_grid.dart';
export 'admin_editor_page.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
    this.eyebrow = 'ITERPREP · QUẢN TRỊ',
    this.maxWidth = 1360,
    this.isForm = false,
  });
  final String title, eyebrow;
  final String? subtitle;
  final List<Widget> children, actions;
  final double maxWidth;
  final bool isForm;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < AdminBreakpoints.compact;
    final wideHeader =
        width >= 1200 &&
        MediaQuery.textScalerOf(context).scale(14) <= 18 &&
        actions.isNotEmpty;
    return AdminScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? AdminSpacing.lg : AdminSpacing.page,
        vertical: compact ? AdminSpacing.xl : AdminSpacing.section,
      ),
      child: Align(
        alignment: isForm ? Alignment.topLeft : Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wideHeader)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: _PageHeading(
                        isForm ? '' : eyebrow,
                        title,
                        subtitle,
                        compact: isForm,
                      ),
                    ),
                    const SizedBox(width: AdminSpacing.xl),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Wrap(
                          spacing: AdminSpacing.sm,
                          runSpacing: AdminSpacing.sm,
                          alignment: WrapAlignment.end,
                          children: actions,
                        ),
                      ),
                    ),
                  ],
                )
              else ...[
                _PageHeading(
                  isForm ? '' : eyebrow,
                  title,
                  subtitle,
                  compact: isForm,
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: AdminSpacing.lg),
                  Wrap(
                    spacing: AdminSpacing.sm,
                    runSpacing: AdminSpacing.sm,
                    children: actions,
                  ),
                ],
              ],
              const SizedBox(height: AdminSpacing.xl),
              Divider(
                height: 1,
                thickness: 1,
                color: AdminColors.resolve(context, AdminColors.line),
              ),
              const SizedBox(height: AdminSpacing.xl),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _PageHeading extends StatelessWidget {
  const _PageHeading(
    this.eyebrow,
    this.title,
    this.subtitle, {
    this.compact = false,
  });
  final String eyebrow, title;
  final String? subtitle;
  final bool compact;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (eyebrow.isNotEmpty) ...[
        Text(eyebrow, style: AdminTypography.kicker(context)),
        const SizedBox(height: AdminSpacing.sm),
      ],
      Semantics(
        header: true,
        child: Text(
          title,
          style: compact
              ? KiteText.of(context).h2
              : AdminTypography.display(context),
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: AdminSpacing.sm),
        Text(
          subtitle!,
          style: AdminTypography.caption(context)
              .copyWith(fontSize: 14, height: 1.55),
        ),
      ],
    ],
  );
}

class Paper extends StatelessWidget {
  const Paper({
    super.key,
    required this.child,
    this.borderColor,
    this.padding,
    this.margin,
    this.title,
    this.description,
    this.trailing,
  });
  final Widget child;
  final Color? borderColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Widget? title, description, trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin ?? const EdgeInsets.only(bottom: KiteSpace.lg),
    child: KiteCard(
      padding: padding,
      title: title is Text ? (title! as Text).data : null,
      trailing: trailing,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null && title is! Text) title!,
          if (description != null) ...[
            description!,
            const SizedBox(height: KiteSpace.lg),
          ],
          child,
        ],
      ),
    ),
  );
}

class AdminButton extends StatelessWidget {
  const AdminButton(
    this.label, {
    super.key,
    this.onPressed,
    this.busy = false,
    this.secondary = false,
    this.destructive = false,
    this.ghost = false,
    this.compact = false,
    this.expand = false,
    this.leading,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool busy, secondary, destructive, ghost, compact, expand;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => KiteButton(
    variant: ghost
        ? KiteButtonVariant.ghost
        : destructive
        ? KiteButtonVariant.destructive
        : secondary
        ? KiteButtonVariant.outline
        : KiteButtonVariant.primary,
    enabled: onPressed != null && !busy,
    expands: expand,
    onPressed: onPressed,
    leading: busy
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : leading,
    child: Text(label),
  );
}

class LabeledField extends StatelessWidget {
  const LabeledField(
    this.label, {
    super.key,
    required this.controller,
    this.enabled = true,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.obscureText = false,
    this.placeholder,
    this.helper,
    this.leading,
    this.trailing,
    this.onChanged,
    this.onSubmitted,
    this.fieldKey,
  });
  final String label;
  final TextEditingController controller;
  final bool enabled, obscureText;
  final int maxLines;
  final int? minLines, maxLength;
  final String? placeholder, helper;
  final Widget? leading, trailing;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => KiteField(
    label: label,
    hint: helper,
    child: obscureText || maxLines == 1
        ? KiteInput(
            key: fieldKey,
            controller: controller,
            enabled: enabled,
            obscure: obscureText,
            placeholder: placeholder,
            leading: leading,
            trailing: trailing,
            semanticLabel: label,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            inputFormatters: [
              if (maxLength != null)
                LengthLimitingTextInputFormatter(maxLength),
            ],
          )
        : Semantics(
            label: label,
            child: ShadTextarea(
              key: fieldKey,
              controller: controller,
              enabled: enabled,
              onChanged: onChanged,
              placeholder: placeholder == null ? null : Text(placeholder!),
              maxLength: maxLength,
              minHeight: (minLines ?? 3) * 24.0,
              maxHeight: maxLines * 24.0 + 48,
            ),
          ),
  );
}

class AdminSwitch extends StatelessWidget {
  const AdminSwitch({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.switchKey,
  });
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Key? switchKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KiteSpace.sm),
    child: KiteSwitch(
      key: switchKey,
      label: label,
      sublabel: subtitle,
      value: value,
      onChanged: onChanged,
    ),
  );
}

enum AdminNoticeTone { info, success, warning, error }

/// Transient action feedback using Kite's existing toaster, once per change.
class AdminToastNotice extends StatefulWidget {
  const AdminToastNotice(
    this.message, {
    super.key,
    this.title,
    this.tone = AdminNoticeTone.info,
  });
  final String message;
  final String? title;
  final AdminNoticeTone tone;

  @override
  State<AdminToastNotice> createState() => _AdminToastNoticeState();
}

class _AdminToastNoticeState extends State<AdminToastNotice> {
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(AdminToastNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message != oldWidget.message ||
        widget.title != oldWidget.title ||
        widget.tone != oldWidget.tone) {
      _schedule();
    }
  }

  void _schedule() {
    final revision = ++_revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _revision) return;
      KiteToast.show(
        context,
        title:
            widget.title ??
            switch (widget.tone) {
              AdminNoticeTone.success => 'Đã hoàn tất',
              AdminNoticeTone.warning => 'Lưu ý',
              AdminNoticeTone.error => 'Chưa hoàn tất thao tác',
              AdminNoticeTone.info => 'Thông báo',
            },
        description: widget.message,
        tone: switch (widget.tone) {
          AdminNoticeTone.info => KiteTone.info,
          AdminNoticeTone.success => KiteTone.success,
          AdminNoticeTone.warning => KiteTone.warning,
          AdminNoticeTone.error => KiteTone.danger,
        },
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Persistent page state, guidance or a read result with optional recovery.
class FeedbackPanel extends StatelessWidget {
  const FeedbackPanel(
    this.message, {
    super.key,
    this.title,
    this.onRetry,
    this.tone = AdminNoticeTone.info,
  });
  final String message;
  final String? title;
  final VoidCallback? onRetry;
  final AdminNoticeTone tone;

  @override
  Widget build(BuildContext context) {
    if (tone == AdminNoticeTone.error && onRetry != null) {
      return AdminErrorState(message: message, title: title, onRetry: onRetry!);
    }
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: KiteSpace.lg),
      child: Container(
        padding: const EdgeInsets.all(KiteSpace.lg),
        decoration: BoxDecoration(
          color: c.muted.withValues(alpha: .4),
          borderRadius: KiteRadius.allMd,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                switch (tone) {
                  AdminNoticeTone.info => LucideIcons.info,
                  AdminNoticeTone.success => LucideIcons.circleCheck,
                  AdminNoticeTone.warning => LucideIcons.shieldAlert,
                  AdminNoticeTone.error => LucideIcons.circleAlert,
                },
                size: 16,
                color: tone == AdminNoticeTone.error
                    ? c.destructive
                    : c.mutedForeground,
              ),
            ),
            const SizedBox(width: KiteSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[
                    Text(
                      title!,
                      style: t.small.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: KiteSpace.xs),
                  ],
                  Semantics(
                    liveRegion: tone == AdminNoticeTone.error,
                    child: Text(message, style: t.muted.copyWith(height: 1.6)),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: KiteSpace.md),
                    KiteButton.outline(
                      onPressed: onRetry,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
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
  Widget build(BuildContext context) => KiteBadge(
    label,
    tone: switch (tone) {
      AdminStatusTone.neutral => KiteTone.neutral,
      AdminStatusTone.accent || AdminStatusTone.info => KiteTone.info,
      AdminStatusTone.success => KiteTone.success,
      AdminStatusTone.warning => KiteTone.warning,
      AdminStatusTone.error => KiteTone.danger,
    },
  );
}

class AdminCodeBlock extends StatelessWidget {
  const AdminCodeBlock(this.code, {super.key, this.label});
  final String code;
  final String? label;

  @override
  Widget build(BuildContext context) => KiteCard(
    title: label,
    child: SelectableText(code, style: AdminTypography.code(context)),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KiteSpace.sm),
    child: Semantics(
      selected: selected,
      enabled: onTap != null,
      child: KiteButton(
        variant: selected
            ? KiteButtonVariant.secondary
            : KiteButtonVariant.outline,
        expands: true,
        enabled: onTap != null,
        onPressed: onTap,
        leading: Icon(
          selected ? LucideIcons.circleCheck : LucideIcons.circle,
          size: 18,
        ),
        child: Text(label),
      ),
    ),
  );
}

class AdminStatGrid extends StatelessWidget {
  const AdminStatGrid({super.key, required this.items});
  final List<AdminStatItem> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KiteSpace.lg),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final minWidth = 200 * scaler.scale(14) / 14;
        final columns =
            ((constraints.maxWidth + KiteSpace.lg) / (minWidth + KiteSpace.lg))
                .floor()
                .clamp(1, items.length.clamp(1, 1000));
        final contentWidth =
            (constraints.maxWidth - (columns - 1) * KiteSpace.lg) / columns -
            2 * KiteSpace.xl -
            2;
        final text = KiteText.of(context);
        double measure(String value, TextStyle style) {
          final painter = TextPainter(
            text: TextSpan(text: value, style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout(maxWidth: contentWidth.clamp(1, double.infinity));
          final height = painter.height;
          painter.dispose();
          return height;
        }

        var height = 140.0;
        for (final item in items) {
          final delta =
              item.footnote ??
              item.breakdown?.entries
                  .map((e) => '${e.key}: ${e.value}')
                  .join(' · ');
          final required =
              2 * KiteSpace.xl +
              2 +
              measure(item.label, text.muted) +
              KiteSpace.sm +
              measure(item.value, text.h3) +
              (delta == null ? 0 : KiteSpace.xs + measure(delta, text.small));
          if (required > height) height = required.ceilToDouble();
        }
        return KiteStatGrid(
          height: height,
          minTileWidth: minWidth,
          children: [
            for (final item in items)
              Semantics(
                label: item.combinedText,
                child: KiteStat(
                  label: item.label,
                  value: item.value,
                  delta:
                      item.footnote ??
                      item.breakdown?.entries
                          .map((e) => '${e.key}: ${e.value}')
                          .join(' · '),
                  deltaTone: switch (item.tone) {
                    AdminStatusTone.success => KiteTone.success,
                    AdminStatusTone.error => KiteTone.danger,
                    _ => KiteTone.neutral,
                  },
                ),
              ),
          ],
        );
      },
    ),
  );
}

class AdminStatItem {
  const AdminStatItem({
    required this.label,
    required this.value,
    this.combinedText,
    this.breakdown,
    this.icon,
    this.tone = AdminStatusTone.neutral,
    this.footnote,
  });
  final String label, value;
  final String? combinedText, footnote;
  final Map<String, dynamic>? breakdown;
  final IconData? icon;
  final AdminStatusTone tone;
}

class AdminSectionHeader extends StatelessWidget {
  const AdminSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.kicker,
    this.trailing,
  });
  final String title;
  final String? subtitle, kicker;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AdminSpacing.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (kicker != null) ...[
                Text(kicker!, style: AdminTypography.kicker(context)),
                const SizedBox(height: 2),
              ],
              Text(title, style: AdminTypography.cardTitle(context)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: AdminTypography.caption(context)),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: AdminSpacing.md),
          trailing!,
        ],
      ],
    ),
  );
}

/// Compact metadata line for server ids, revisions, timestamps.
class AdminMetaRow extends StatelessWidget {
  const AdminMetaRow({
    super.key,
    required this.label,
    required this.value,
    this.tabular = false,
  });
  final String label, value;
  final bool tabular;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: LayoutBuilder(
      builder: (context, box) {
        final name = Text(
          label,
          style: AdminTypography.caption(context)
              .copyWith(fontWeight: FontWeight.w600),
        );
        final text = Text(
          value,
          style: tabular
              ? AdminTypography.code(context)
              : AdminTypography.body(context),
        );
        if (box.maxWidth < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 21) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              name,
              const SizedBox(height: AdminSpacing.xs),
              text,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 148, child: name),
            const SizedBox(width: AdminSpacing.sm),
            Expanded(child: text),
          ],
        );
      },
    ),
  );
}

/// Shared cursor pagination bar.
class AdminPaginationBar extends StatelessWidget {
  const AdminPaginationBar({
    super.key,
    required this.canPrevious,
    required this.canNext,
    required this.onPrevious,
    required this.onNext,
    this.previousLabel = 'Trang trước',
    this.nextLabel = 'Trang tiếp',
    this.currentPage,
  });
  final bool canPrevious, canNext;
  final VoidCallback onPrevious, onNext;
  final String previousLabel, nextLabel;
  final int? currentPage;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AdminSpacing.xs),
    child: Wrap(
      spacing: AdminSpacing.sm,
      runSpacing: AdminSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AdminButton(
          previousLabel,
          secondary: true,
          compact: true,
          leading: const Icon(LucideIcons.chevronLeft, size: 15),
          onPressed: canPrevious ? onPrevious : null,
        ),
        if (currentPage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KiteSpace.sm),
            child: Text(
              'Trang $currentPage',
              style: KiteText.of(context).small,
            ),
          ),
        AdminButton(
          nextLabel,
          secondary: true,
          compact: true,
          leading: const Icon(LucideIcons.chevronRight, size: 15),
          onPressed: canNext ? onNext : null,
        ),
      ],
    ),
  );
}

/// Native single-select option from the same shadcn components used by Kite.
class AdminChoiceOption extends ShadOption<String> {
  AdminChoiceOption({super.key, required String label, required super.value})
    : super(child: Text(label));
}

class AdminDropdown extends StatelessWidget {
  const AdminDropdown(
    this.label, {
    super.key,
    required this.choices,
    required this.onChanged,
    this.value,
    this.leading,
    this.expand = false,
  });
  final String label;
  final Map<String, String> choices;
  final ValueChanged<String>? onChanged;
  final String? value;
  final Widget? leading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final defaultWidth = (size.width - 32).clamp(1.0, 260.0);
    Widget trigger() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: KiteSpace.sm)],
        Flexible(child: Text(label)),
      ],
    );
    Widget select(double width) => Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: Semantics(
        container: true,
        child: ShadSelect<String>(
          key: ValueKey((value, Object.hashAll(choices.keys))),
          initialValue: choices.containsKey(value) ? value : null,
          enabled: onChanged != null && choices.isNotEmpty,
          minWidth: expand ? width : (width < 180 ? width : 180),
          maxWidth: width,
          maxHeight: (size.height - 96).clamp(48.0, 360.0),
          effects: AdminMotion.resolve(context) == Duration.zero
              ? const []
              : null,
          popoverReverseDuration: AdminMotion.resolve(context) == Duration.zero
              ? Duration.zero
              : null,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          placeholder: trigger(),
          selectedOptionBuilder: (_, _) => trigger(),
          options: [
            for (final entry in choices.entries)
              AdminChoiceOption(label: entry.value, value: entry.key),
          ],
          onChanged: (selected) {
            if (selected != null && choices.containsKey(selected)) {
              onChanged?.call(selected);
            }
          },
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : defaultWidth;
        return select(expand ? available : defaultWidth.clamp(0, available));
      },
    );
  }
}

String errorMessage(Object error) => error is ApiFailure
    ? error.message
    : 'Chưa tải được dữ liệu. Vui lòng thử lại.';

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message, {
  bool destructive = true,
  String confirmLabel = 'Xác nhận',
  IconData? icon,
}) async {
  final reduced = AdminMotion.resolve(context) == Duration.zero;
  return await showShadDialog<bool>(
        context: context,
        animateIn: reduced ? const [] : null,
        animateOut: reduced ? const [] : null,
        builder: (dialogContext) => ShadDialog.alert(
          key: const ValueKey('admin-confirm-dialog'),
          constraints: BoxConstraints.tightFor(
            width: (MediaQuery.sizeOf(dialogContext).width - 48)
                .clamp(0, 440)
                .toDouble(),
          ),
          radius: BorderRadius.circular(16),
          removeBorderRadiusWhenTiny: false,
          padding: const EdgeInsets.all(24),
          gap: 16,
          actionsGap: 12,
          titleTextAlign: TextAlign.start,
          descriptionTextAlign: TextAlign.start,
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: destructive
                      ? KiteColors.of(dialogContext).destructive
                            .withValues(alpha: .1)
                      : KiteColors.of(dialogContext).muted,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ExcludeSemantics(
                  child: Icon(
                    icon ??
                        (destructive
                            ? Icons.warning_amber_rounded
                            : Icons.info_outline),
                    size: 24,
                    color: destructive
                        ? KiteColors.of(dialogContext).destructive
                        : KiteColors.of(dialogContext).foreground,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: KiteText.of(dialogContext).h4.copyWith(height: 1.3),
              ),
            ],
          ),
          description: Text(
            message,
            style: KiteText.of(dialogContext).muted.copyWith(height: 1.6),
          ),
          actions: [
            AdminButton(
              'Hủy',
              secondary: true,
              onPressed: () => Navigator.pop(dialogContext, false),
            ),
            AdminButton(
              confirmLabel,
              destructive: destructive,
              onPressed: () => Navigator.pop(dialogContext, true),
            ),
          ],
        ),
      ) ??
      false;
}

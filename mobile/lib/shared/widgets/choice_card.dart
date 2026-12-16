import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

/// Selectable answer card with explicit selected, normal and disabled states.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.leadingLabel,
    this.subtitle,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final String? leadingLabel, subtitle;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fill = AppColors.resolve(
      context,
      !enabled
          ? AppColors.disabledFill
          : selected
          ? AppColors.choiceSelectedFill
          : AppColors.surface,
    );
    final border = AppColors.resolve(
      context,
      !enabled
          ? AppColors.disabledBorder
          : selected
          ? AppColors.choiceSelectedBorder
          : AppColors.line,
    );
    final ink = AppColors.resolve(
      context,
      enabled ? AppColors.ink : AppColors.disabledInk,
    );
    final accent = AppColors.resolve(
      context,
      !enabled
          ? AppColors.disabledInk
          : selected
          ? AppColors.choiceSelectedBorder
          : AppColors.muted,
    );
    return Semantics(
      selected: selected,
      button: true,
      enabled: enabled,
      inMutuallyExclusiveGroup: true,
      child: AnimatedContainer(
        duration: AppMotion.resolve(context),
        curve: AppMotion.curve,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: CupertinoButton(
          padding: const EdgeInsets.all(AppSpacing.lg),
          alignment: Alignment.centerLeft,
          onPressed: onTap,
          child: Row(
            children: [
              Icon(
                selected
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
                size: 22,
                color: accent,
              ),
              const SizedBox(width: AppSpacing.md),
              if (leadingLabel != null) ...[
                Text(
                  leadingLabel!,
                  style: AppTypography.bodyStrong(context)
                      .copyWith(color: accent),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppTypography.body(context)
                          .copyWith(fontSize: 15.5, color: ink),
                    ),
                    if (subtitle != null)
                      Text(subtitle!, style: AppTypography.caption(context)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

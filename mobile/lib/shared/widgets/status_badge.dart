import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

enum StatusTone { neutral, accent, info, success, warning, error }

/// Compact status pill. The label is rendered exactly as supplied.
class StatusBadge extends StatelessWidget {
  const StatusBadge(
    this.label, {
    super.key,
    this.tone = StatusTone.neutral,
    this.icon,
  });
  final String label;
  final StatusTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (fill, border, foreground) = switch (tone) {
      StatusTone.neutral => (AppColors.tint, AppColors.line, AppColors.muted),
      StatusTone.accent => (
        AppColors.tint,
        AppColors.choiceSelectedBorder,
        AppColors.kickerInk,
      ),
      StatusTone.info => (
        AppColors.infoSurface,
        AppColors.infoBorder,
        AppColors.info,
      ),
      StatusTone.success => (
        AppColors.successSurface,
        AppColors.successBorder,
        AppColors.success,
      ),
      StatusTone.warning => (
        AppColors.warningSurface,
        AppColors.warningBorder,
        AppColors.warning,
      ),
      StatusTone.error => (
        AppColors.errorSurface,
        AppColors.errorBorder,
        AppColors.error,
      ),
    };
    final color = AppColors.resolve(context, foreground);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.resolve(context, fill),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.resolve(context, border)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 13, color: color)
          else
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
                fontFamily: AppTypography.family,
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

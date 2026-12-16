import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

enum NoticeTone { info, success, warning, error }

class Notice extends StatelessWidget {
  const Notice(
    this.message, {
    super.key,
    this.icon,
    this.tone = NoticeTone.info,
  });
  final String message;
  final IconData? icon;
  final NoticeTone tone;

  static IconData _icon(NoticeTone tone) => switch (tone) {
    NoticeTone.info => CupertinoIcons.info_circle,
    NoticeTone.success => CupertinoIcons.checkmark_circle,
    NoticeTone.warning => CupertinoIcons.exclamationmark_triangle,
    NoticeTone.error => CupertinoIcons.exclamationmark_circle,
  };

  @override
  Widget build(BuildContext context) {
    final (fill, border, accent) = switch (tone) {
      NoticeTone.info => (AppColors.tint, AppColors.line, AppColors.kickerInk),
      NoticeTone.success => (
        AppColors.successSurface,
        AppColors.successBorder,
        AppColors.success,
      ),
      NoticeTone.warning => (
        AppColors.warningSurface,
        AppColors.warningBorder,
        AppColors.warning,
      ),
      NoticeTone.error => (
        AppColors.errorSurface,
        AppColors.errorBorder,
        AppColors.error,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.resolve(context, fill),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.resolve(context, border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ?? _icon(tone),
            size: 20,
            color: AppColors.resolve(context, accent),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              message,
              style: AppTypography.body(context)
                  .copyWith(fontSize: 13.5, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

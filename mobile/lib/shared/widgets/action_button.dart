import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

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
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final disabled = onPressed == null && !busy;
    final fill = AppColors.resolve(
      context,
      disabled
          ? AppColors.disabledFill
          : secondary
          ? AppColors.interactiveSecondary
          : AppColors.interactivePrimary,
    );
    final foreground = AppColors.resolve(
      context,
      disabled
          ? AppColors.disabledInk
          : secondary
          ? AppColors.onInteractiveSecondary
          : AppColors.onInteractivePrimary,
    );
    final border = AppColors.resolve(
      context,
      disabled
          ? AppColors.disabledBorder
          : AppColors.interactiveSecondaryBorder,
    );
    return SizedBox(
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: secondary || disabled ? Border.all(color: border) : null,
        ),
        child: CupertinoButton(
          color: fill,
          disabledColor: fill,
          borderRadius: BorderRadius.circular(AppRadius.control),
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: AppSpacing.lg,
          ),
          onPressed: enabled ? onPressed : null,
          child: busy
              ? CupertinoActivityIndicator(color: foreground)
              : Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppTypography.button(foreground),
                ),
        ),
      ),
    );
  }
}

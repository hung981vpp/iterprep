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

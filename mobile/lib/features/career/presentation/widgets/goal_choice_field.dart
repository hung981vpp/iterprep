import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

class GoalChoiceField extends StatelessWidget {
  const GoalChoiceField({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
  });
  final String label, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: AppTypography.bodyStrong(context).copyWith(fontSize: 13),
        ),
        const SizedBox(height: AppSpacing.sm),
        DecoratedBox(
          decoration: appFieldDecoration(context, enabled: enabled),
          child: CupertinoButton(
            padding: const EdgeInsets.all(14),
            onPressed: onTap,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    style: AppTypography.body(context).copyWith(
                      color: AppColors.resolve(
                        context,
                        enabled ? AppColors.ink : AppColors.disabledInk,
                      ),
                    ),
                  ),
                ),
                Icon(
                  CupertinoIcons.chevron_down,
                  size: 16,
                  color: AppColors.resolve(
                    context,
                    enabled ? AppColors.muted : AppColors.disabledInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

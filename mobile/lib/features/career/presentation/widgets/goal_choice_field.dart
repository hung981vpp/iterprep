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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      CupertinoButton(
        padding: const EdgeInsets.all(14),
        color: AppColors.resolve(context, AppColors.background),
        onPressed: onTap,
        child: Row(
          children: [
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  color: AppColors.resolve(context, AppColors.ink),
                ),
              ),
            ),
            const Icon(CupertinoIcons.chevron_down, size: 16),
          ],
        ),
      ),
    ],
  );
}

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';
import 'paper_card.dart';

class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: onTap,
    child: PaperCard(
      padding: AppSpacing.lg,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.resolve(context, AppColors.tint),
              borderRadius: BorderRadius.circular(AppRadius.input),
            ),
            child: Icon(
              icon,
              size: 20,
              color: AppColors.resolve(context, AppColors.primary),
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTypography.bodyStrong(context)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppTypography.caption(context)),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(
            CupertinoIcons.chevron_right,
            size: 16,
            color: AppColors.resolve(context, AppColors.muted),
          ),
        ],
      ),
    ),
  );
}

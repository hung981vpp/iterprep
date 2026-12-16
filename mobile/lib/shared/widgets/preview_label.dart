import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

/// Editorial masthead shared by every page: navy emblem, wordmark, hairline.
class PreviewLabel extends StatelessWidget {
  const PreviewLabel({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: AppColors.resolve(context, AppColors.brandNavy),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: AppColors.resolve(context, AppColors.brandNavyBorder),
          ),
        ),
        child: const Icon(
          CupertinoIcons.circle_lefthalf_fill,
          size: 13,
          color: AppColors.brandCream,
        ),
      ),
      const SizedBox(width: AppSpacing.sm),
      Text(
        'IterPrep',
        style: AppTypography.kicker(context).copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: AppColors.resolve(context, AppColors.headingInk),
        ),
      ),
      const SizedBox(width: AppSpacing.md),
      Expanded(
        child: Container(
          height: 1,
          color: AppColors.resolve(context, AppColors.line),
        ),
      ),
    ],
  );
}

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

/// A bordered block for question code or technical text.
class CodePanel extends StatelessWidget {
  const CodePanel(this.code, {super.key, this.label});
  final String code;
  final String? label;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.resolve(context, AppColors.codeSurface),
      borderRadius: BorderRadius.circular(AppRadius.input),
      border: Border.all(color: AppColors.resolve(context, AppColors.line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(label!, style: AppTypography.kicker(context)),
          const SizedBox(height: AppSpacing.sm),
        ],
        Text(code, style: AppTypography.code(context)),
      ],
    ),
  );
}

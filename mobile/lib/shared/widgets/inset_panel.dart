import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

/// Quiet recessed block inside a [PaperCard]: metrics, criteria, citations.
class InsetPanel extends StatelessWidget {
  const InsetPanel({
    super.key,
    required this.child,
    this.color,
    this.borderColor,
    this.padding = AppSpacing.md,
  });
  final Widget child;
  final Color? color, borderColor;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: AppColors.resolve(context, color ?? AppColors.paper),
      borderRadius: BorderRadius.circular(AppRadius.input),
      border: Border.all(
        color: AppColors.resolve(context, borderColor ?? AppColors.line),
      ),
    ),
    child: child,
  );
}

/// One-pixel editorial rule with consistent vertical rhythm.
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.space = AppSpacing.md});
  final double space;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: space),
    child: Container(
      height: 1,
      color: AppColors.resolve(context, AppColors.line),
    ),
  );
}

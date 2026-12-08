import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.color,
    this.padding = 20,
  });
  final Widget child;
  final Color? color;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: AppColors.resolve(context, color ?? AppColors.surface),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.resolve(context, AppColors.line)),
    ),
    child: child,
  );
}

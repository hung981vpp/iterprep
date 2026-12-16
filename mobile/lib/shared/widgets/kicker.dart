import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

class Kicker extends StatelessWidget {
  const Kicker(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: AppTypography.kicker(
      context,
    ).copyWith(color: AppColors.resolve(context, color ?? AppColors.kickerInk)),
  );
}

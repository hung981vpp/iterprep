import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

class MutedText extends StatelessWidget {
  const MutedText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: AppColors.resolve(context, AppColors.muted),
      height: 1.6,
    ),
  );
}

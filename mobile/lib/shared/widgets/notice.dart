import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';
import 'paper_card.dart';

class Notice extends StatelessWidget {
  const Notice(
    this.message, {
    super.key,
    this.icon = CupertinoIcons.info_circle,
  });
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => PaperCard(
    color: AppColors.tint,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 20,
          color: AppColors.resolve(context, AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );
}

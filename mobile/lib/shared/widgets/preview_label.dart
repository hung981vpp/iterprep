import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

class PreviewLabel extends StatelessWidget {
  const PreviewLabel({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        CupertinoIcons.circle_lefthalf_fill,
        size: 18,
        color: AppColors.resolve(context, AppColors.primary),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'TRẮC NGHIỆM 247',
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 1.5,
            fontWeight: FontWeight.w700,
            color: AppColors.resolve(context, AppColors.primary),
          ),
        ),
      ),
      const Text('BẢN MẪU', style: TextStyle(fontSize: 10, letterSpacing: 1)),
    ],
  );
}

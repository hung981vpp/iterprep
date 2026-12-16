import 'package:cupertino_ui/cupertino_ui.dart';

import '../../core/theme/app_theme.dart';

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: AppSpacing.section,
      bottom: AppSpacing.md,
    ),
    child: Semantics(
      header: true,
      child: Text(title, style: heading(20, context: context)),
    ),
  );
}

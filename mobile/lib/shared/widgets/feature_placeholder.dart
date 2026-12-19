import 'package:cupertino_ui/cupertino_ui.dart';

import 'widgets.dart';

/// Empty states only; this widget must not fabricate service responses.
class FeaturePlaceholder extends StatelessWidget {
  const FeaturePlaceholder({
    super.key,
    required this.title,
    required this.eyebrow,
    required this.message,
    required this.icon,
    this.back = false,
  });
  final String title, eyebrow, message;
  final IconData icon;
  final bool back;
  @override
  Widget build(BuildContext context) => AppPage(
    title: title,
    compact: true,
    eyebrow: eyebrow,
    back: back,
    children: [Notice(message, icon: icon)],
  );
}

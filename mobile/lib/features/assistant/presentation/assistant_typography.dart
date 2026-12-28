import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';

/// Owner-requested Google Sans preview, limited to the assistant screen.
abstract final class AssistantTypography {
  static const family = 'GoogleSans';

  static TextStyle section(BuildContext c) =>
      AppTypography.section(c).copyWith(fontFamily: family);
  static TextStyle body(BuildContext c) =>
      AppTypography.body(c).copyWith(fontFamily: family);
  static TextStyle bodyStrong(BuildContext c) =>
      AppTypography.bodyStrong(c).copyWith(fontFamily: family);
  static TextStyle caption(BuildContext c) =>
      AppTypography.caption(c).copyWith(fontFamily: family);
}

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

abstract final class AuthColors {
  static const background = AppColors.paper;
  static const ink = AppColors.navy;
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF716F69),
    darkColor: Color(0xFFC3BCAD),
  );
  static const secondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFFFF),
    darkColor: Color(0xFF282D26),
  );
  static const googleBackground = Color(0xFF131314);
  static const googleForeground = Color(0xFFF2F2F2);
}

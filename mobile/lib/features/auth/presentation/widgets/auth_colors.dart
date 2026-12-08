import 'package:cupertino_ui/cupertino_ui.dart';

abstract final class AuthColors {
  static const background = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF5F0E7),
    darkColor: Color(0xFF1D201C),
  );
  static const ink = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF19243A),
    darkColor: Color(0xFFF6F0E5),
  );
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

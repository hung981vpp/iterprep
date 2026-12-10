import 'package:cupertino_ui/cupertino_ui.dart';

abstract final class AppColors {
  static const paper = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF5F0E7),
    darkColor: Color(0xFF1D201C),
  );
  static const navy = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF19243A),
    darkColor: Color(0xFFF6F0E5),
  );
  static const background = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF7F4EE),
    darkColor: Color(0xFF1D201C),
  );
  static const surface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF282D26),
  );
  static const ink = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF302D28),
    darkColor: Color(0xFFF6F0E5),
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF70685D),
    darkColor: Color(0xFFC3BCAD),
  );
  static const primary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFFEDB592),
  );
  static const onPrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF352016),
  );
  static const tint = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1E7DB),
    darkColor: Color(0xFF39372D),
  );
  static const line = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFDED8CD),
    darkColor: Color(0xFF484E42),
  );
  static const success = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF355E46),
    darkColor: Color(0xFFA8CBA7),
  );
  static const error = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFA13032),
    darkColor: Color(0xFFFFB5AE),
  );
  static const hero = Color(0xFF394B3F);
  static const cream = Color(0xFFFFF8E8);
  static Color resolve(BuildContext context, Color color) =>
      CupertinoDynamicColor.resolve(color, context);
}

TextStyle heading(double size) => TextStyle(
  fontFamily: 'BeVietnamPro',
  fontSize: size,
  height: 1.25,
  fontWeight: FontWeight.w600,
);

CupertinoThemeData appTheme(Brightness brightness) => CupertinoThemeData(
  brightness: brightness,
  primaryColor: AppColors.primary,
  scaffoldBackgroundColor: AppColors.background,
  barBackgroundColor: AppColors.background,
  textTheme: CupertinoTextThemeData(
    actionTextStyle: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 16),
    navActionTextStyle: const TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 16,
    ),
    navLargeTitleTextStyle: const TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 32,
      fontWeight: FontWeight.w700,
    ),
    primaryColor: AppColors.primary,
    textStyle: const TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 15,
      height: 1.55,
      color: AppColors.ink,
    ),
    navTitleTextStyle: const TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: AppColors.ink,
    ),
    tabLabelTextStyle: const TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 10,
    ),
  ),
);

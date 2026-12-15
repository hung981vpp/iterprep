import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract final class AdminColors {
  static const background = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF7F4EE),
    darkColor: Color(0xFF211F1B),
  );
  static const paper = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF292722),
  );
  static const ink = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF302D28),
    darkColor: Color(0xFFF5EEE3),
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF70685D),
    darkColor: Color(0xFFC2B5A4),
  );
  static const primary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFFF1B38C),
  );
  static const line = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFDED8CD),
    darkColor: Color(0xFF51493D),
  );
}

const adminTheme = CupertinoThemeData(
  primaryColor: AdminColors.primary,
  scaffoldBackgroundColor: AdminColors.background,
  barBackgroundColor: AdminColors.paper,
  textTheme: CupertinoTextThemeData(
    actionTextStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 16),
    navActionTextStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 16),
    navTitleTextStyle: TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 17,
      fontWeight: FontWeight.w600,
    ),
    navLargeTitleTextStyle: TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 32,
      fontWeight: FontWeight.w700,
    ),
    textStyle: TextStyle(
      fontFamily: 'BeVietnamPro',
      fontSize: 15,
      height: 1.6,
      color: AdminColors.ink,
    ),
    primaryColor: AdminColors.primary,
  ),
);

final adminBrightnessProvider = NotifierProvider<AdminBrightness, Brightness?>(
  AdminBrightness.new,
);

class AdminBrightness extends Notifier<Brightness?> {
  @override
  Brightness? build() => null;
  void set(Brightness? value) => state = value;
}

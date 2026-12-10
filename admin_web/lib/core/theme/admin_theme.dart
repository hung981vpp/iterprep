import 'package:cupertino_ui/cupertino_ui.dart';

abstract final class AdminColors {
  static const background = Color(0xFFF7F4EE);
  static const paper = Color(0xFFFFFCF7);
  static const ink = Color(0xFF302D28);
  static const muted = Color(0xFF70685D);
  static const primary = Color(0xFF8C492D);
  static const line = Color(0xFFDED8CD);
}

const adminTheme = CupertinoThemeData(
  brightness: Brightness.light,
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

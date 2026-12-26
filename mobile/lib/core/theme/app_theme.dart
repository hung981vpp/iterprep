import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

/// Warm Editorial x Midnight Navy tokens.
///
/// Roles are deliberately separate and must not be swapped:
/// * brand*      - identity colors that never invert between themes.
/// * surfaces    - canvas, cards, inputs and code blocks.
/// * foreground  - text/icons on surfaces; never used as a fill.
/// * interactive - buttons, tabs, selection and disabled states.
/// * semantic    - info/success/warning/error foreground, fill and border.
abstract final class AppColors {
  // Brown banner backgrounds keep cream text legible in both appearance modes.
  static const homeHeaderSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFF6F3B27),
  );
  // Brand: Midnight Navy and Warm Cream keep their identity in both themes.
  static const brandNavy = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFF162238),
  );
  static const brandNavySurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFF1B2942),
  );
  static const brandNavyBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF283856),
    darkColor: Color(0xFF32476B),
  );
  static const brandCream = Color(0xFFFAF5EB);
  static const onBrandNavyMuted = Color(0xFFD6D0C4);
  static const brandTerracotta = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFFE5A47E),
  );

  // Surfaces and borders.
  static const background = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF6F1E7),
    darkColor: Color(0xFF0F1623),
  );
  static const paper = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF2ECE0),
    darkColor: Color(0xFF141D2E),
  );
  static const surface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF182336),
  );
  static const tint = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFEAE1D3),
    darkColor: Color(0xFF212F47),
  );
  static const inputSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF131C2C),
  );
  static const codeSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFEFE8DC),
    darkColor: Color(0xFF131C2B),
  );
  static const line = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFD6CEBF),
    darkColor: Color(0xFF2D3C57),
  );
  static const borderStrong = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFBDB3A2),
    darkColor: Color(0xFF3E5173),
  );

  // Foreground: text and icons only.
  static const headingInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFFF6F0E6),
  );
  static const ink = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF272521),
    darkColor: Color(0xFFECE6DC),
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF5F594F),
    darkColor: Color(0xFFB5B0A6),
  );
  static const kickerInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFFF0B693),
  );
  static const codeInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFFE8EEF7),
  );
  static const disabledInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF7D766B),
    darkColor: Color(0xFF6E7C94),
  );

  // Interactive.
  static const interactivePrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFFE8AE8A),
  );
  static const onInteractivePrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFAF5EB),
    darkColor: Color(0xFF141B29),
  );
  static const interactiveSecondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF1E2B42),
  );
  static const onInteractiveSecondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFFF2ECE1),
  );
  static const interactiveSecondaryBorder =
      CupertinoDynamicColor.withBrightness(
        color: Color(0xFFC8BFAE),
        darkColor: Color(0xFF384B6B),
      );
  static const primary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFFEDB592),
  );
  static const onPrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF1F140E),
  );
  static const tabSelected = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF182338),
    darkColor: Color(0xFFF3BE9C),
  );
  static const tabUnselected = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF5F594F),
    darkColor: Color(0xFFAAB4C4),
  );
  static const tabIndicator = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFE6DDD0),
    darkColor: Color(0xFF24344F),
  );
  static const choiceSelectedFill = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFEFE7DA),
    darkColor: Color(0xFF20304A),
  );
  static const choiceSelectedBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8C492D),
    darkColor: Color(0xFFEDB592),
  );
  static const disabledFill = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFE5DFD3),
    darkColor: Color(0xFF1A2334),
  );
  static const disabledBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFD5CEC1),
    darkColor: Color(0xFF27344B),
  );

  // Semantic feedback.
  static const info = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF1E3A5F),
    darkColor: Color(0xFFB8D4F5),
  );
  static const infoSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFEAEFF6),
    darkColor: Color(0xFF162438),
  );
  static const infoBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFB9C8DC),
    darkColor: Color(0xFF2E486B),
  );
  static const success = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF21573B),
    darkColor: Color(0xFF9ED6B5),
  );
  static const successSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFE6F1EB),
    darkColor: Color(0xFF142A23),
  );
  static const successBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFB3D4C1),
    darkColor: Color(0xFF295343),
  );
  static const warning = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF7A4811),
    darkColor: Color(0xFFF2C991),
  );
  static const warningSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF8EFE1),
    darkColor: Color(0xFF2C2318),
  );
  static const warningBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFDEC196),
    darkColor: Color(0xFF5A4529),
  );
  static const error = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF93282A),
    darkColor: Color(0xFFFFB4AE),
  );
  static const errorSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFAEAE9),
    darkColor: Color(0xFF311B21),
  );
  static const errorBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFDFB3B2),
    darkColor: Color(0xFF63333C),
  );

  // Compatibility names used by screens that are migrated in Stage 2.
  static const hero = brandNavySurface;
  static const cream = brandCream;

  static Color resolve(BuildContext context, Color color) =>
      CupertinoDynamicColor.resolve(color, context);
}

abstract final class AppSpacing {
  static const double xs = 4,
      sm = 8,
      md = 12,
      lg = 16,
      xl = 20,
      xxl = 24,
      section = 28,
      page = 32;
}

abstract final class AppRadius {
  static const double sm = 10,
      input = 12,
      control = 14,
      card = 16,
      hero = 20,
      pill = 999;
}

abstract final class AppMotion {
  static const fast = Duration(milliseconds: 160);
  static const regular = Duration(milliseconds: 220);
  static const curve = Curves.easeOutCubic;

  /// Collapses to zero when the platform asks to reduce motion.
  static Duration resolve(BuildContext context, [Duration duration = fast]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Mobile interface typography uses bundled Google Sans. Colors resolve per theme.
abstract final class AppTypography {
  static const family = 'GoogleSans';

  static TextStyle display(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 30,
    height: 1.24,
    letterSpacing: -.4,
    fontWeight: FontWeight.w700,
    color: AppColors.resolve(c, AppColors.headingInk),
  );
  static TextStyle section(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 20,
    height: 1.28,
    letterSpacing: -.2,
    fontWeight: FontWeight.w700,
    color: AppColors.resolve(c, AppColors.headingInk),
  );
  static TextStyle cardTitle(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 17,
    height: 1.32,
    fontWeight: FontWeight.w600,
    color: AppColors.resolve(c, AppColors.headingInk),
  );
  static TextStyle body(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.55,
    color: AppColors.resolve(c, AppColors.ink),
  );
  static TextStyle bodyStrong(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: AppColors.resolve(c, AppColors.ink),
  );
  static TextStyle caption(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 12.5,
    height: 1.5,
    color: AppColors.resolve(c, AppColors.muted),
  );
  static TextStyle kicker(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 11,
    height: 1.3,
    letterSpacing: 1.4,
    fontWeight: FontWeight.w600,
    color: AppColors.resolve(c, AppColors.kickerInk),
  );
  static TextStyle code(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 13.5,
    height: 1.5,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: AppColors.resolve(c, AppColors.codeInk),
  );

  /// Fixed-width digits so server estimates, counts and dates align.
  static TextStyle tabular(TextStyle style) =>
      style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  static TextStyle button(Color color) => TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: color,
  );
  static TextStyle tabLabel(Color color, {bool selected = false}) => TextStyle(
    fontFamily: family,
    fontSize: 11,
    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
    color: color,
  );
}

/// Backwards-compatible heading helper. Pass [context] to resolve the ink.
TextStyle heading(
  double size, {
  BuildContext? context,
  Color? color,
  FontWeight weight = FontWeight.w700,
}) => TextStyle(
  fontFamily: AppTypography.family,
  fontSize: size,
  height: 1.25,
  letterSpacing: size >= 26 ? -.4 : -.2,
  fontWeight: weight,
  color:
      color ??
      (context == null
          ? null
          : AppColors.resolve(context, AppColors.headingInk)),
);

/// Text field chrome shared by every Cupertino input.
BoxDecoration appFieldDecoration(BuildContext context, {bool enabled = true}) =>
    BoxDecoration(
      color: AppColors.resolve(
        context,
        enabled ? AppColors.inputSurface : AppColors.disabledFill,
      ),
      borderRadius: BorderRadius.circular(AppRadius.input),
      border: Border.all(
        color: AppColors.resolve(
          context,
          enabled ? AppColors.borderStrong : AppColors.disabledBorder,
        ),
      ),
    );

/// Transparent, edge-to-edge system bars whose icon contrast follows the theme.
/// Used for gesture and three-button navigation alike.
SystemUiOverlayStyle appSystemOverlayStyle(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final icons = dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    systemStatusBarContrastEnforced: false,
    statusBarIconBrightness: icons,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: const Color(0x00000000),
    systemNavigationBarDividerColor: const Color(0x00000000),
    systemNavigationBarContrastEnforced: false,
    systemNavigationBarIconBrightness: icons,
  );
}

CupertinoThemeData appTheme(Brightness brightness) => CupertinoThemeData(
  brightness: brightness,
  primaryColor: AppColors.primary,
  scaffoldBackgroundColor: AppColors.background,
  barBackgroundColor: AppColors.background,
  textTheme: const CupertinoTextThemeData(
    actionTextStyle: TextStyle(fontFamily: AppTypography.family, fontSize: 16),
    navActionTextStyle: TextStyle(
      fontFamily: AppTypography.family,
      fontSize: 16,
    ),
    navLargeTitleTextStyle: TextStyle(
      fontFamily: AppTypography.family,
      fontSize: 32,
      fontWeight: FontWeight.w700,
      color: AppColors.headingInk,
    ),
    primaryColor: AppColors.primary,
    textStyle: TextStyle(
      fontFamily: AppTypography.family,
      fontSize: 15,
      height: 1.55,
      color: AppColors.ink,
    ),
    navTitleTextStyle: TextStyle(
      fontFamily: AppTypography.family,
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: AppColors.headingInk,
    ),
    tabLabelTextStyle: TextStyle(
      fontFamily: AppTypography.family,
      fontSize: 10,
    ),
  ),
);

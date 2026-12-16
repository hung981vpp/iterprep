import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Warm Editorial x Midnight Navy tokens for Admin Web.
///
/// Mirrors the mobile `AppColors` roles: brand colors never invert, foreground
/// colors are for text/icons only, interactive colors are for controls.
abstract final class AdminColors {
  // Brand.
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
  static const sidebar = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1EAE0),
    darkColor: Color(0xFF141D2E),
  );
  static const paper = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFCF7),
    darkColor: Color(0xFF182336),
  );
  static const surface = paper;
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

  // Foreground.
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

  /// Always resolve dynamic colors before putting them in a decoration.
  static Color resolve(BuildContext context, Color color) =>
      CupertinoDynamicColor.resolve(color, context);
}

abstract final class AdminSpacing {
  static const double xs = 4,
      sm = 8,
      md = 12,
      lg = 16,
      xl = 20,
      xxl = 24,
      section = 28,
      page = 32;
}

abstract final class AdminRadius {
  static const double sm = 10,
      input = 12,
      control = 14,
      card = 16,
      hero = 20,
      pill = 999;
}

abstract final class AdminMotion {
  static const fast = Duration(milliseconds: 160);
  static const regular = Duration(milliseconds: 220);
  static const curve = Curves.easeOutCubic;

  static Duration resolve(BuildContext context, [Duration duration = fast]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

abstract final class AdminTypography {
  static const family = 'BeVietnamPro';

  static TextStyle display(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 30,
    height: 1.25,
    letterSpacing: -.4,
    fontWeight: FontWeight.w700,
    color: AdminColors.resolve(c, AdminColors.headingInk),
  );
  static TextStyle cardTitle(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 18,
    height: 1.32,
    fontWeight: FontWeight.w600,
    color: AdminColors.resolve(c, AdminColors.headingInk),
  );
  static TextStyle body(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.55,
    color: AdminColors.resolve(c, AdminColors.ink),
  );
  static TextStyle bodyStrong(BuildContext c) =>
      body(c).copyWith(fontWeight: FontWeight.w600, height: 1.4);
  static TextStyle caption(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 12.5,
    height: 1.5,
    color: AdminColors.resolve(c, AdminColors.muted),
  );
  static TextStyle kicker(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 11,
    height: 1.3,
    letterSpacing: 1.4,
    fontWeight: FontWeight.w600,
    color: AdminColors.resolve(c, AdminColors.kickerInk),
  );
  static TextStyle code(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 13.5,
    height: 1.5,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: AdminColors.resolve(c, AdminColors.codeInk),
  );
  static TextStyle button(Color color) => TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: color,
  );
}

BoxDecoration adminFieldDecoration(
  BuildContext context, {
  bool enabled = true,
}) => BoxDecoration(
  color: AdminColors.resolve(
    context,
    enabled ? AdminColors.inputSurface : AdminColors.disabledFill,
  ),
  borderRadius: BorderRadius.circular(AdminRadius.input),
  border: Border.all(
    color: AdminColors.resolve(
      context,
      enabled ? AdminColors.borderStrong : AdminColors.disabledBorder,
    ),
  ),
);

CupertinoThemeData buildAdminTheme([Brightness? brightness]) =>
    CupertinoThemeData(
      brightness: brightness,
      primaryColor: AdminColors.primary,
      scaffoldBackgroundColor: AdminColors.background,
      barBackgroundColor: AdminColors.paper,
      textTheme: const CupertinoTextThemeData(
        actionTextStyle: TextStyle(
          fontFamily: AdminTypography.family,
          fontSize: 16,
        ),
        navActionTextStyle: TextStyle(
          fontFamily: AdminTypography.family,
          fontSize: 16,
        ),
        navTitleTextStyle: TextStyle(
          fontFamily: AdminTypography.family,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: AdminColors.headingInk,
        ),
        navLargeTitleTextStyle: TextStyle(
          fontFamily: AdminTypography.family,
          fontSize: 32,
          fontWeight: FontWeight.w700,
          color: AdminColors.headingInk,
        ),
        textStyle: TextStyle(
          fontFamily: AdminTypography.family,
          fontSize: 15,
          height: 1.6,
          color: AdminColors.ink,
        ),
        primaryColor: AdminColors.primary,
      ),
    );

final adminTheme = buildAdminTheme();

final adminBrightnessProvider = NotifierProvider<AdminBrightness, Brightness?>(
  AdminBrightness.new,
);

class AdminBrightness extends Notifier<Brightness?> {
  @override
  Brightness? build() => null;
  void set(Brightness? value) => state = value;
}

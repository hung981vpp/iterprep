import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoDynamicColor;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/shadcn.dart';

import 'admin_theme_store.dart';

/// Presentation aliases for the upstream Kite Slate theme.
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
    color: Color(0xFFFFFFFF),
    darkColor: Color(0xFF020817),
  );
  static const sidebar = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFFFF),
    darkColor: Color(0xFF020817),
  );
  static const paper = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFFFF),
    darkColor: Color(0xFF020817),
  );
  static const surface = paper;
  static const tint = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1F5F9),
    darkColor: Color(0xFF1E293B),
  );
  static const inputSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFFFF),
    darkColor: Color(0xFF020817),
  );
  static const codeSurface = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1F5F9),
    darkColor: Color(0xFF1E293B),
  );
  static const line = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFE2E8F0),
    darkColor: Color(0xFF1E293B),
  );
  static const borderStrong = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF475569),
    darkColor: Color(0xFF94A3B8),
  );

  // Foreground.
  static const headingInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF020817),
    darkColor: Color(0xFFF8FAFC),
  );
  static const ink = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF020817),
    darkColor: Color(0xFFF8FAFC),
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF475569),
    darkColor: Color(0xFF94A3B8),
  );
  static const kickerInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF475569),
    darkColor: Color(0xFF94A3B8),
  );
  static const codeInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF020817),
    darkColor: Color(0xFFF8FAFC),
  );
  static const disabledInk = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF475569),
    darkColor: Color(0xFF94A3B8),
  );

  // Interactive.
  static const interactivePrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF0F172A),
    darkColor: Color(0xFFF8FAFC),
  );
  static const onInteractivePrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF8FAFC),
    darkColor: Color(0xFF0F172A),
  );
  static const interactiveSecondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFFFF),
    darkColor: Color(0xFF020817),
  );
  static const onInteractiveSecondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF0F172A),
    darkColor: Color(0xFFF8FAFC),
  );
  static const interactiveSecondaryBorder =
      CupertinoDynamicColor.withBrightness(
        color: Color(0xFFE2E8F0),
        darkColor: Color(0xFF1E293B),
      );
  static const primary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF0F172A),
    darkColor: Color(0xFFF8FAFC),
  );
  static const onPrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF8FAFC),
    darkColor: Color(0xFF0F172A),
  );
  static const tabSelected = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF0F172A),
    darkColor: Color(0xFFF8FAFC),
  );
  static const tabUnselected = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF475569),
    darkColor: Color(0xFF94A3B8),
  );
  static const tabIndicator = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1F5F9),
    darkColor: Color(0xFF1E293B),
  );
  static const choiceSelectedFill = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1F5F9),
    darkColor: Color(0xFF1E293B),
  );
  static const choiceSelectedBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF0F172A),
    darkColor: Color(0xFFF8FAFC),
  );
  static const disabledFill = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFF1F5F9),
    darkColor: Color(0xFF1E293B),
  );
  static const disabledBorder = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFE2E8F0),
    darkColor: Color(0xFF1E293B),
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

  static bool isDark(BuildContext context) {
    final shad = ShadTheme.maybeOf(context);
    if (shad != null) return shad.brightness == Brightness.dark;
    return Theme.of(context).brightness == Brightness.dark;
  }

  static Color pick(Color color, Brightness brightness) {
    if (color is CupertinoDynamicColor) {
      return brightness == Brightness.dark ? color.darkColor : color.color;
    }
    return color;
  }

  /// Always resolve dynamic colors before putting them in a decoration.
  static Color resolve(BuildContext context, Color color) =>
      pick(color, isDark(context) ? Brightness.dark : Brightness.light);
}

abstract final class AdminSpacing {
  static const double xs = 4,
      sm = 8,
      md = 12,
      lg = 16,
      xl = 24,
      xxl = 32,
      section = 28,
      page = 32;
}

abstract final class AdminRadius {
  static const double sm = 8,
      input = 10,
      control = 12,
      card = 14,
      hero = 18,
      pill = 999;
}

abstract final class AdminBreakpoints {
  static const double compact = 640;
  static const double navigation = 900;
  static const double desktop = 1120;
}

abstract final class AdminMotion {
  static const fast = Duration(milliseconds: 160);
  static const regular = Duration(milliseconds: 220);
  static const curve = Curves.easeOutCubic;

  static Duration resolve(BuildContext context, [Duration duration = fast]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Fade through the content pane; the persistent admin shell stays still.
class AdminPageTransitionsBuilder extends PageTransitionsBuilder {
  const AdminPageTransitionsBuilder();

  @override
  Duration get transitionDuration => AdminMotion.fast;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(
      opacity: animation.drive(
        CurveTween(curve: const Interval(.2, 1, curve: AdminMotion.curve)),
      ),
      child: FadeTransition(
        opacity: secondaryAnimation.drive(
          Tween<double>(begin: 1, end: 0).chain(
            CurveTween(curve: const Interval(0, .2, curve: Curves.easeOut)),
          ),
        ),
        child: child,
      ),
    );
  }
}

abstract final class AdminTypography {
  static const family = 'BeVietnamPro';

  static TextStyle display(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 28,
    height: 1.24,
    letterSpacing: -.4,
    fontWeight: FontWeight.w700,
    color: AdminColors.resolve(c, AdminColors.headingInk),
  );
  static TextStyle section(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 20,
    height: 1.3,
    letterSpacing: -.2,
    fontWeight: FontWeight.w700,
    color: AdminColors.resolve(c, AdminColors.headingInk),
  );
  static TextStyle cardTitle(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 17,
    height: 1.32,
    fontWeight: FontWeight.w600,
    color: AdminColors.resolve(c, AdminColors.headingInk),
  );
  static TextStyle body(BuildContext c) => TextStyle(
    fontFamily: family,
    fontSize: 14.5,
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
    letterSpacing: 1.35,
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
  static TextStyle tabular(BuildContext c, {double size = 24}) => TextStyle(
    fontFamily: family,
    fontSize: size,
    height: 1.2,
    letterSpacing: -.3,
    fontWeight: FontWeight.w700,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: AdminColors.resolve(c, AdminColors.headingInk),
  );
  static TextStyle button(Color color) => TextStyle(
    fontFamily: family,
    fontSize: 14.5,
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

ShadColorScheme buildAdminColorScheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = dark
      ? const ShadSlateColorScheme.dark()
      : const ShadSlateColorScheme.light();
  return base.copyWith(
    // Slate 600 keeps small labels AA on the muted Slate 100 surface.
    mutedForeground: dark ? base.mutedForeground : const Color(0xff475569),
    destructive: dark ? const Color(0xfff87171) : const Color(0xffdc2626),
    destructiveForeground: dark
        ? const Color(0xff030712)
        : const Color(0xffffffff),
  );
}

ShadThemeData buildAdminShadTheme(Brightness brightness) => ShadThemeData(
  brightness: brightness,
  colorScheme: buildAdminColorScheme(brightness),
  textTheme: ShadTextTheme(family: AdminTypography.family),
  buttonSizesTheme: const ShadButtonSizesTheme(
    regular: ShadButtonSizeTheme(
      height: 36,
      padding: EdgeInsets.symmetric(horizontal: 12),
    ),
  ),
  primaryToastTheme: const ShadToastTheme(
    alignment: Alignment.topRight,
    showCloseIconOnlyWhenHovered: false,
  ),
  destructiveToastTheme: const ShadToastTheme(
    alignment: Alignment.topRight,
    showCloseIconOnlyWhenHovered: false,
  ),
);

ThemeData buildAdminMaterialTheme(Brightness brightness) {
  final scheme = buildAdminColorScheme(brightness);
  final base = ThemeData(
    brightness: brightness,
    fontFamily: AdminTypography.family,
    useMaterial3: true,
  );
  return base.copyWith(
    brightness: brightness,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const AdminPageTransitionsBuilder(),
      },
    ),
    scaffoldBackgroundColor: scheme.background,
    canvasColor: scheme.card,
    cardColor: scheme.card,
    dividerColor: scheme.border,
    focusColor: scheme.ring.withValues(alpha: .16),
    hoverColor: scheme.accent.withValues(alpha: .55),
    splashColor: scheme.accent.withValues(alpha: .4),
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: scheme.primary,
      onPrimary: scheme.primaryForeground,
      secondary: scheme.secondary,
      onSecondary: scheme.secondaryForeground,
      error: scheme.destructive,
      onError: scheme.destructiveForeground,
      surface: scheme.card,
      onSurface: scheme.foreground,
      outline: scheme.border,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: AdminTypography.family,
      bodyColor: scheme.foreground,
      displayColor: AdminColors.pick(AdminColors.headingInk, brightness),
    ),
  );
}

ThemeMode adminThemeMode(Brightness? brightness) => switch (brightness) {
  null => ThemeMode.system,
  Brightness.light => ThemeMode.light,
  Brightness.dark => ThemeMode.dark,
};

final adminThemeStoreProvider = Provider<AdminThemeStore>(
  (ref) => const AdminThemeStore(),
);

final adminBrightnessProvider = NotifierProvider<AdminBrightness, Brightness?>(
  AdminBrightness.new,
);

class AdminBrightness extends Notifier<Brightness?> {
  @override
  Brightness? build() => switch (ref.watch(adminThemeStoreProvider).read()) {
    'light' => Brightness.light,
    'dark' => Brightness.dark,
    _ => null,
  };

  void set(Brightness? value) {
    state = value;
    ref.read(adminThemeStoreProvider).write(switch (value) {
      Brightness.light => 'light',
      Brightness.dark => 'dark',
      null => 'system',
    });
  }
}

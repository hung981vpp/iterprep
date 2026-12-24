import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/auth.dart';
import '../features/auth/mobile_login_provider.dart';
import '../features/profile/presentation/appearance_controller.dart';
import 'router.dart';

class IterPrepApp extends ConsumerWidget {
  const IterPrepApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Observe callbacks even when the login screen is not open.
    ref.watch(authSessionProvider);
    ref.watch(mobileLoginTrackingProvider);
    final brightness = ref.watch(brightnessProvider);
    return CupertinoApp.router(
      title: 'IterPrep',
      debugShowCheckedModeBanner: false,
      theme: appTheme(brightness),
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        // The launch intro tints the system bars; restore them per theme.
        value: appSystemOverlayStyle(brightness),
        child: LiquidGlassWidgets.wrap(
          theme: GlassThemeData(
            brightness: brightness,
            light: const GlassThemeVariant(
              quality: GlassQuality.standard,
              settings: GlassThemeSettings(
                glassColor: Color(0x24FFFCF7),
                blur: 8,
                chromaticAberration: 0,
              ),
            ),
            dark: const GlassThemeVariant(
              quality: GlassQuality.standard,
              settings: GlassThemeSettings(
                glassColor: Color(0x38182336),
                blur: 8,
                chromaticAberration: 0,
              ),
            ),
          ),
          // Bridge legacy Cupertino internals while Flutter completes its UI split.
          // ignore: deprecated_member_use
          child: CupertinoUiCompatibilityBridge(child: child!),
        ),
      ),
    );
  }
}

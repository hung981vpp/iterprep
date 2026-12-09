import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/auth.dart';
import '../features/profile/presentation/appearance_controller.dart';
import 'router.dart';

class TracNghiemApp extends ConsumerWidget {
  const TracNghiemApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Observe callbacks even when the login screen is not open.
    ref.watch(authSessionProvider);
    return CupertinoApp.router(
      title: 'Trắc Nghiệm 247',
      debugShowCheckedModeBanner: false,
      theme: appTheme(ref.watch(brightnessProvider)),
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => LiquidGlassWidgets.wrap(
        theme: GlassThemeData(
          brightness: ref.watch(brightnessProvider),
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
              glassColor: Color(0x33282D26),
              blur: 8,
              chromaticAberration: 0,
            ),
          ),
        ),
        // Bridge legacy Cupertino internals while Flutter completes its UI split.
        // ignore: deprecated_member_use
        child: CupertinoUiCompatibilityBridge(child: child!),
      ),
    );
  }
}

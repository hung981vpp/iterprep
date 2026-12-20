import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
// shadcn_ui currently consumes Flutter's legacy ThemeMode.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy show ThemeMode;
import 'package:kite_ui/shadcn.dart';

import '../core/theme/admin_theme.dart';
import '../features/auth/presentation/access_gate.dart';
import 'router.dart';

class AdminApp extends ConsumerWidget {
  const AdminApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brightness = ref.watch(adminBrightnessProvider);
    final lightShad = buildAdminShadTheme(Brightness.light);
    final darkShad = buildAdminShadTheme(Brightness.dark);
    return ShadApp.custom(
      theme: lightShad,
      darkTheme: darkShad,
      themeMode: switch (brightness) {
        null => legacy.ThemeMode.system,
        Brightness.light => legacy.ThemeMode.light,
        Brightness.dark => legacy.ThemeMode.dark,
      },
      appBuilder: (context) => MaterialApp.router(
        title: 'IterPrep · Quản trị',
        themeMode: adminThemeMode(brightness),
        theme: buildAdminMaterialTheme(Brightness.light),
        darkTheme: buildAdminMaterialTheme(Brightness.dark),
        debugShowCheckedModeBanner: false,
        locale: const Locale('vi'),
        supportedLocales: const [Locale('vi'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalShadLocalizations.delegate,
        ],
        routerConfig: ref.watch(routerProvider),
        builder: (context, child) => ShadAppBuilder(
          child:
              // Bridge legacy Material internals used by shadcn_ui 0.57.4.
              // ignore: deprecated_member_use
              MaterialUiCompatibilityBridge(child: AccessGate(child: child!)),
        ),
      ),
    );
  }
}

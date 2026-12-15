import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/admin_theme.dart';
import 'router.dart';
import '../features/auth/presentation/access_gate.dart';

class AdminApp extends ConsumerWidget {
  const AdminApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => CupertinoApp.router(
    title: 'IterPrep · Quản trị',
    theme: adminTheme.copyWith(brightness: ref.watch(adminBrightnessProvider)),
    debugShowCheckedModeBanner: false,
    locale: const Locale('vi'),
    supportedLocales: const [Locale('vi'), Locale('en')],
    localizationsDelegates: const [
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    routerConfig: ref.watch(routerProvider),
    builder: (context, child) =>
        // Bridge legacy Cupertino internals used by the current dependencies.
        // ignore: deprecated_member_use
        CupertinoUiCompatibilityBridge(child: AccessGate(child: child!)),
  );
}

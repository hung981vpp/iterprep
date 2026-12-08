import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    );
  }
}

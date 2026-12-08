import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter/foundation.dart' show kDebugMode;

import '../core/storage/preferences_provider.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/auth_providers.dart';
import 'app.dart';
import 'startup_screen.dart';
import 'startup_services.dart';

class AppStartup extends StatefulWidget {
  const AppStartup({super.key, required this.load});

  final Future<StartupServices> Function() load;

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  StartupServices? _services;
  bool _failed = false;
  bool _introFinished = false;
  bool _showIntro = true;

  bool get _reducedMotion => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final services = await widget.load();
      if (mounted) {
        setState(() {
          _services = services;
          if (_introFinished && _reducedMotion) _showIntro = false;
        });
      }
    } catch (error, stack) {
      // Keep tokens and platform error details out of startup logs.
      if (kDebugMode) {
        debugPrint('[startup] initialization failed: ${error.runtimeType}');
        if (error is MissingPluginException) {
          debugPrint('[startup] missing plugin: ${error.message}');
        }
        debugPrintStack(label: '[startup] stack', stackTrace: stack);
      }
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  void _finishIntro() {
    setState(() {
      _introFinished = true;
      if (_services != null && _reducedMotion) _showIntro = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = _services;
    final ready = services != null && _introFinished;
    return ColoredBox(
      color: StartupScreen.background,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          // Mount the destination during the intro so image decoding and first
          // layout happen before the fade, not in its first animation frame.
          if (services != null)
            IgnorePointer(
              key: const ValueKey('application'),
              ignoring: _showIntro,
              child: ExcludeSemantics(
                excluding: _showIntro,
                child: ProviderScope(
                  key: const ValueKey('application'),
                  overrides: [
                    preferencesProvider.overrideWithValue(services.preferences),
                    authRepositoryProvider.overrideWithValue(services.auth),
                  ],
                  child: const TracNghiemApp(),
                ),
              ),
            ),
          if (_showIntro)
            IgnorePointer(
              key: const ValueKey('startup-overlay'),
              ignoring: ready,
              child: AnimatedOpacity(
                key: const ValueKey('startup-fade'),
                opacity: ready ? 0 : 1,
                duration: _reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 800),
                curve: Curves.easeInOut,
                onEnd: () {
                  if (ready && mounted) setState(() => _showIntro = false);
                },
                child: CupertinoApp(
                  key: const ValueKey('startup'),
                  title: 'Trắc Nghiệm 247',
                  debugShowCheckedModeBanner: false,
                  theme: appTheme(Brightness.light),
                  locale: const Locale('vi'),
                  supportedLocales: const [Locale('vi'), Locale('en')],
                  localizationsDelegates: const [
                    GlobalCupertinoLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                  ],
                  // No temporary Navigator: incoming links belong to the real
                  // router once initialization is complete.
                  builder: (context, child) => StartupScreen(
                    loading: services == null && !_failed,
                    onRetry: _failed ? _retry : null,
                    onIntroFinished: _finishIntro,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

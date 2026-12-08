import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'startup.dart';
import 'ios_debug_plugins.dart';
import 'startup_services.dart';

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerIosDebugPlugins();
  usePathUrlStrategy();
  runApp(const AppStartup(load: loadStartupServices));
}

import 'package:flutter/foundation.dart';
import 'package:google_sign_in_ios/google_sign_in_ios.dart';
import 'package:path_provider_foundation/path_provider_foundation.dart';
import 'package:shared_preferences_foundation/shared_preferences_foundation.dart';
import 'package:url_launcher_ios/url_launcher_ios.dart';

/// xcross 2.1.3 does not invoke the generated Dart registrant after `R`.
/// Native plugins remain installed; reselect their Dart implementations in
/// each debug isolate. Standard release startup keeps automatic registration.
void registerIosDebugPlugins() {
  if (kIsWeb || !kDebugMode || defaultTargetPlatform != TargetPlatform.iOS) {
    return;
  }
  PathProviderFoundation.registerWith();
  GoogleSignInIOS.registerWith();
  SharedPreferencesFoundation.registerWith();
  UrlLauncherIOS.registerWith();
}

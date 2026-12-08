import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/data/initialize_auth.dart';
import '../features/auth/domain/auth_repository.dart';

class StartupServices {
  const StartupServices({required this.preferences, required this.auth});

  final SharedPreferences preferences;
  final AuthRepository auth;
}

Future<StartupServices> loadStartupServices() async => StartupServices(
  preferences: await SharedPreferences.getInstance(),
  auth: await initializeAuth(),
);

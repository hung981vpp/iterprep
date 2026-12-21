import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../features/auth/auth_providers.dart';
import '../features/auth/data/admin_callback_location.dart'
    if (dart.library.js_interop) '../features/auth/data/admin_callback_location_web.dart';
import '../features/auth/data/supabase_admin_auth.dart';
import '../features/auth/domain/admin_auth.dart';

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  AdminAuth auth = const UnavailableAdminAuth();
  if (AppConfig.supabaseUrl.startsWith('https://') &&
      AppConfig.supabasePublishableKey.startsWith('sb_publishable_')) {
    try {
      final base = Uri.base;
      final supabase = await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        publishableKey: AppConfig.supabasePublishableKey,
        debug: false,
        authOptions: FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
          localStorage: SharedPreferencesLocalStorage(
            persistSessionKey:
                'tn247.admin.${Uri.parse(AppConfig.supabaseUrl).host}',
          ),
          detectSessionInUriPredicate: (uri) =>
              AdminCallback.accepts(uri, base),
        ),
      );
      auth = SupabaseAdminAuth(supabase.client, AdminCallback.redirect(base));
    } catch (_) {
      auth = const UnavailableAdminAuth(
        'Chưa khởi tạo được đăng nhập. Vui lòng tải lại trang.',
      );
    }
  }
  // Supabase has finished consuming the PKCE URL before hash routing starts.
  normalizeAdminCallbackLocation();
  runApp(
    ProviderScope(
      overrides: [adminAuthProvider.overrideWithValue(auth)],
      child: const AdminApp(),
    ),
  );
}

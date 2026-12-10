import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../domain/auth_repository.dart';
import 'auth_callback.dart';
import 'native_google_sign_in.dart';
import 'secure_auth_storage.dart';
import 'supabase_auth_repository.dart';
import 'unavailable_auth_repository.dart';

Future<AuthRepository> initializeAuth() async {
  final url = Uri.tryParse(AppConfig.supabaseUrl);
  if (url == null ||
      url.scheme != 'https' ||
      url.host.isEmpty ||
      !AppConfig.supabasePublishableKey.startsWith('sb_publishable_')) {
    return const UnavailableAuthRepository();
  }
  final webBase = Uri.base;
  // Keep the existing storage namespace when renaming the product to IterPrep.
  final storagePrefix = 'tracnghiem247.auth.${url.host}';
  const storage = FlutterSecureStorage();
  try {
    final supabase = await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabasePublishableKey,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        localStorage: kIsWeb
            ? null
            : SecureAuthStorage(storage, sessionKey: '$storagePrefix.session'),
        pkceAsyncStorage: kIsWeb
            ? null
            : SecurePkceStorage(storage, prefix: '$storagePrefix.pkce'),
        detectSessionInUriPredicate: (uri) =>
            AuthCallback.accepts(uri, isWeb: kIsWeb, webBase: webBase),
      ),
    );
    return SupabaseAuthRepository(
      supabase.client,
      redirectUrl: AuthCallback.redirectUrl(isWeb: kIsWeb, webBase: webBase),
      nativeGoogle:
          !kIsWeb &&
              (defaultTargetPlatform == TargetPlatform.iOS ||
                  defaultTargetPlatform == TargetPlatform.android)
          ? NativeGoogleSignIn(
              iosClientId: AppConfig.googleIosClientId,
              webClientId: AppConfig.googleWebClientId,
            )
          : null,
    );
  } catch (_) {
    return const UnavailableAuthRepository(
      'Chưa khởi tạo được đăng nhập. Vui lòng mở lại ứng dụng và thử lại.',
    );
  }
}
